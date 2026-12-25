package org.typecarrier.android.transport

import org.typecarrier.android.config.CarrierTiming
import java.io.IOException
import java.net.InetSocketAddress
import java.net.Socket
import java.time.Instant
import java.time.temporal.ChronoUnit
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import org.typecarrier.android.copy.CarrierCopy
import org.typecarrier.android.protocol.CarrierDeliveryReceipt
import org.typecarrier.android.protocol.CarrierDeliveryTarget
import org.typecarrier.android.protocol.CarrierDeviceIdentity
import org.typecarrier.android.protocol.CarrierEnvelope
import org.typecarrier.android.protocol.CarrierJson
import org.typecarrier.android.protocol.CarrierPayload
import org.typecarrier.android.protocol.CarrierPostPasteAction
import uniffi.carrier_core.CoreCloseReason
import uniffi.carrier_core.CoreHelloMode
import uniffi.carrier_core.CoreIdentity
import uniffi.carrier_core.CorePeer
import uniffi.carrier_core.CoreRole
import uniffi.carrier_core.CoreSession
import uniffi.carrier_core.CoreSessionEvent
import uniffi.carrier_core.CoreSessionException

/**
 * One protocol v2 connection from this phone to a Mac. The protocol (handshake, encryption,
 * pairing codes, heartbeats) runs in the shared Rust core; this class owns the socket, the read
 * loop and the heartbeat timer, and turns sent texts into envelopes with delivery receipts.
 */
class AndroidV2CarrierClient(
    private val host: String,
    private val port: Int,
    private val identity: CoreIdentity,
    private val onClosed: (CarrierConnection) -> Unit = {},
) : CarrierConnection {
    sealed interface Outcome {
        data class Established(val peer: CorePeer) : Outcome
        /**
         * `reason` is null when the network failed or the handshake timed out rather than the
         * protocol closing. [detail] is for diagnostics; callers map the reason to copy.
         */
        data class Closed(val reason: CoreCloseReason?, val detail: String) : Outcome
    }

    @Volatile private var socket: Socket? = null
    @Volatile private var session: CoreSession? = null
    @Volatile var peer: CorePeer? = null
        private set
    @Volatile override var latestTarget: CarrierDeliveryTarget? = null
        private set
    @Volatile override var onTargetChange: ((CarrierDeliveryTarget) -> Unit)? = null
    @Volatile override var lastReceivedAtMillis: Long = System.currentTimeMillis()
        private set
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val outcome = CompletableDeferred<Outcome>()
    private val envelopes = Channel<CarrierEnvelope>(Channel.BUFFERED)
    private val writeLock = Any()
    private val sendMutex = Mutex()
    private val closed = AtomicBoolean(false)
    private var onPairingCode: (String) -> Unit = {}

    override val isOpen: Boolean get() = !closed.get() && session?.isEstablished() == true

    /**
     * Pairs when [remoteStaticKey] is null (the phone shows a code and waits for the Mac's
     * confirmation), otherwise reconnects to the Mac that owns that key.
     */
    suspend fun connect(
        remoteStaticKey: ByteArray?,
        connectTimeoutMillis: Int = CONNECT_TIMEOUT_MS,
        onPairingCode: (String) -> Unit = {},
    ): Outcome =
        withContext(Dispatchers.IO) {
            this@AndroidV2CarrierClient.onPairingCode = onPairingCode
            val nextSocket = Socket()
            socket = nextSocket
            try {
                nextSocket.tcpNoDelay = true
                nextSocket.keepAlive = true
                nextSocket.connect(InetSocketAddress(host, port), connectTimeoutMillis)
            } catch (error: IOException) {
                close()
                return@withContext Outcome.Closed(null, error.localizedMessage ?: error.javaClass.simpleName)
            }
            val mode = if (remoteStaticKey == null) CoreHelloMode.PAIR else CoreHelloMode.CONNECT
            val nextSession = CoreSession(CoreRole.Initiator(mode, remoteStaticKey), identity, nowMs(), null)
            session = nextSession
            scope.launch { readLoop(nextSocket, nextSession) }
            apply(nextSession.start())

            val deadline = if (remoteStaticKey == null) PAIRING_TIMEOUT_MS else HANDSHAKE_TIMEOUT_MS
            val result = withTimeoutOrNull(deadline) { outcome.await() }
                // A timeout says nothing about the pairing being gone, so it is not HANDSHAKE_FAILED.
                ?: Outcome.Closed(null, "Handshake timed out after $deadline ms")
            if (result is Outcome.Established) {
                scope.launch { tickLoop(nextSession) }
            } else {
                close()
            }
            result
        }

    override suspend fun sendText(
        text: String,
        deviceName: String,
        postPasteAction: CarrierPostPasteAction?,
    ): CarrierDeliveryReceipt? = sendMutex.withLock {
        withContext(Dispatchers.IO) {
            val activeSession = session?.takeIf { isOpen } ?: throw CarrierConnectionClosedException()
            val payload = CarrierPayload(
                id = UUID.randomUUID().toString().uppercase(),
                // Whole seconds: the Mac decodes ISO 8601 without fractions.
                createdAt = Instant.now().truncatedTo(ChronoUnit.SECONDS).toString(),
                text = text,
                postPasteAction = postPasteAction,
            )
            val envelope = CarrierEnvelope.text(
                payload = payload,
                sender = CarrierDeviceIdentity(displayName = deviceName, deviceID = identity.deviceId),
            )
            val events = try {
                activeSession.sendEnvelope(CarrierJson.encode(envelope))
            } catch (error: CoreSessionException.MessageTooLarge) {
                throw CarrierUserFacingException(CarrierCopy.Sender.sendTooLong)
            }
            apply(events)
            withTimeout(RECEIPT_TIMEOUT_MS) {
                var matched: CarrierDeliveryReceipt? = null
                while (matched == null) {
                    val receipt = envelopes.receive().receipt
                    if (receipt?.payloadID == payload.id) matched = receipt
                }
                matched
            }
        }
    }

    override fun setWatchesFocus(watches: Boolean) {
        val activeSession = session?.takeIf { isOpen } ?: return
        if (peer?.capabilities?.contains(CarrierEnvelope.CAPABILITY_TARGET_FOCUS) != true) return
        scope.launch {
            sendMutex.withLock {
                runCatching { apply(activeSession.sendEnvelope(CarrierJson.encode(CarrierEnvelope.watch(watches)))) }
            }
        }
    }

    override fun close() {
        if (!closed.compareAndSet(false, true)) return
        session?.let { runCatching { write(it.shutdown()) } }
        if (!outcome.isCompleted) outcome.complete(Outcome.Closed(CoreCloseReason.SHUTDOWN, "Closed locally"))
        runCatching { socket?.close() }
        envelopes.close()
        scope.cancel()
        onClosed(this)
    }

    // MARK: - Socket

    private fun readLoop(socket: Socket, session: CoreSession) {
        val buffer = ByteArray(READ_BUFFER_SIZE)
        val message = try {
            val input = socket.getInputStream()
            while (!closed.get()) {
                val count = input.read(buffer)
                if (count < 0) break
                lastReceivedAtMillis = System.currentTimeMillis()
                apply(session.receive(buffer.copyOf(count), nowMs()))
            }
            "Peer closed the connection"
        } catch (error: IOException) {
            error.localizedMessage ?: error.javaClass.simpleName
        }
        if (!outcome.isCompleted) outcome.complete(Outcome.Closed(null, message))
        close()
    }

    private suspend fun tickLoop(session: CoreSession) {
        while (scope.isActive && !closed.get()) {
            delay(TICK_INTERVAL_MS)
            apply(session.tick(nowMs()))
        }
    }

    private fun apply(events: List<CoreSessionEvent>) {
        for (event in events) {
            when (event) {
                is CoreSessionEvent.Write -> write(listOf(event))
                is CoreSessionEvent.PairingCodeReady -> {
                    peer = event.peer
                    onPairingCode(event.code)
                }
                is CoreSessionEvent.Established -> {
                    peer = event.peer
                    outcome.complete(Outcome.Established(event.peer))
                }
                is CoreSessionEvent.Received -> {
                    // Unknown kinds fail to decode and are dropped, so a newer receiver can't break this.
                    val envelope = runCatching { CarrierJson.decodeEnvelope(event.envelopeJson) }.getOrNull()
                    val target = envelope?.target
                    if (envelope?.kind == CarrierEnvelope.Kind.Target && target != null) {
                        latestTarget = target
                        onTargetChange?.invoke(target)
                    } else if (envelope != null) {
                        envelopes.trySend(envelope)
                    }
                }
                is CoreSessionEvent.Closed -> {
                    outcome.complete(Outcome.Closed(event.reason, "Closed by protocol: ${event.reason}"))
                    close()
                }
            }
        }
    }

    private fun write(events: List<CoreSessionEvent>) {
        val output = socket?.takeUnless { it.isClosed }?.getOutputStream() ?: return
        synchronized(writeLock) {
            for (event in events) {
                if (event is CoreSessionEvent.Write) output.write(event.bytes)
            }
            output.flush()
        }
    }

    companion object {
        const val CONNECT_TIMEOUT_MS = CarrierTiming.CONNECT_TIMEOUT_MILLIS.toInt()
        const val HANDSHAKE_TIMEOUT_MS = CarrierTiming.HANDSHAKE_TIMEOUT_MILLIS
        /** The handshake, then the time the person has to compare codes and confirm on the Mac. */
        const val PAIRING_TIMEOUT_MS = CarrierTiming.HANDSHAKE_TIMEOUT_MILLIS + CarrierTiming.PAIRING_DECISION_TIMEOUT_MILLIS
        const val RECEIPT_TIMEOUT_MS = CarrierTiming.DELIVERY_RECEIPT_TIMEOUT_MILLIS
        const val TICK_INTERVAL_MS = 2_000L
        private const val READ_BUFFER_SIZE = 64 * 1024

        private fun nowMs(): ULong = System.currentTimeMillis().toULong()
    }
}

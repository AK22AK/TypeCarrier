package org.typecarrier.android.transport

import org.typecarrier.android.domain.NearbyReceivers
import org.typecarrier.android.domain.DeviceNameLimit
import android.content.Context
import android.os.Build
import android.provider.Settings
import java.io.Closeable
import java.util.Locale
import java.util.UUID
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.typecarrier.android.copy.CarrierCopy
import org.typecarrier.android.domain.AppAppearance
import org.typecarrier.android.domain.TargetWhileTyping
import org.typecarrier.android.protocol.CarrierDeliveryReceipt
import org.typecarrier.android.protocol.CarrierDeliveryTarget
import org.typecarrier.android.protocol.CarrierEnvelope
import org.typecarrier.android.protocol.CarrierPostPasteAction
import uniffi.carrier_core.CoreCloseReason
import uniffi.carrier_core.CoreIdentity
import uniffi.carrier_core.CorePlatform
import org.typecarrier.android.domain.SendWithReturnGesture

/** A failure whose message is written for the person; any other error's message is raw and stays in diagnostics. */
open class CarrierUserFacingException(message: String) : Exception(message)

/**
 * The connection was already closed when a text was about to be written, so nothing reached the
 * receiver and sending again on a new connection cannot paste it twice.
 */
class CarrierConnectionClosedException : CarrierUserFacingException(CarrierCopy.Sender.sendFailed)

/** Shown while pairing: the same code appears on the Mac, which confirms it. */
data class AndroidPairingPrompt(val macName: String, val code: String)

sealed interface AndroidConnectResult {
    data object Connected : AndroidConnectResult
    /**
     * The receiver closed the session for [reason]. `pairingRemoved` is true when it no longer
     * knows this phone and the stored pairing was dropped.
     */
    data class Rejected(val reason: CoreCloseReason, val pairingRemoved: Boolean = false) : AndroidConnectResult
    /**
     * The network failed before the receiver answered (refused, unreachable, timed out, dropped).
     * [detail] is the raw socket error, for diagnostics only.
     */
    data class Unreachable(val detail: String) : AndroidConnectResult
    /** A pairing code was shown but the pairing did not complete (timed out or the link dropped). */
    data class PairingUnfinished(val detail: String) : AndroidConnectResult
}

interface AndroidCarrierRepository : Closeable {
    val connectedServices: StateFlow<List<MacService>>
    /** Each connected receiver's front app or locked screen, by service ID; absent until reported. */
    val receiverTargets: StateFlow<Map<String, CarrierDeliveryTarget>>
    val services: StateFlow<List<MacService>>
    val discoveryError: StateFlow<String?>
    val discoveryPrecondition: StateFlow<AndroidDiscoveryPrecondition>
    /** The name the system gives this phone; the fallback when no custom name is set. */
    val deviceName: String
    /** True when the system gave no user-assigned name, so [deviceName] is only the model. */
    val deviceNameIsGeneric: Boolean get() = false
    /** True when the system's name was longer than a device name may be, so [deviceName] is cut short. */
    val deviceNameIsTruncated: Boolean get() = false
    val trustedMacs: List<MacService>
    val pairingPrompt: StateFlow<AndroidPairingPrompt?>
    var manualHost: String
    var manualPort: String
    var senderDisplayName: String
    /** Off until the first connection turns it on, unless the person set it themselves. */
    var launchesIntoInputMode: Boolean
    /** True once [launchesIntoInputMode] has been stored, by the person or the first connection. */
    val hasStoredLaunchesIntoInputMode: Boolean get() = true
    /** Light, dark, or whatever the system uses. */
    var appearance: AppAppearance
    /** Where the send target goes while the keyboard is up. */
    var targetWhileTyping: TargetWhileTyping
    /** When on, a hide-keyboard button sits beside save-draft while typing. */
    var showsHideKeyboardButton: Boolean
    /** Experimental input sensing: marks the send button with whether the Mac's focus takes text. */
    var inputSensingEnabled: Boolean
        get() = false
        set(_) {}
    /** Asks connected receivers to read their focus, or to stop. */
    fun setWatchesFocus(watches: Boolean) {}
    /** When on, a long press on the send button sends and then presses Return on the Mac. */
    var longPressSendsReturn: Boolean
    /** Which gesture sends with Return while [longPressSendsReturn] is on. */
    var sendWithReturnGesture: SendWithReturnGesture
    /** When on, the home screen shows the keep-screen-on toggle beside the send button. */
    var showsKeepScreenOnToggle: Boolean
    /** The keep-screen-on toggle's last state; only takes effect while the toggle is shown. */
    var keepsScreenOn: Boolean
    /** Paired computers the person disconnected ([disconnectKey]); not connected again until they ask. */
    var disconnectedMacIDs: Set<String>
    /** The person's order of receivers ([disconnectKey]), first is preferred (see [ReceiverOrder]). */
    var receiverOrder: List<String>
    /** What the person decided about unpaired computers nearby ([disconnectKey]). */
    var nearbyReceivers: NearbyReceivers
        get() = NearbyReceivers()
        set(_) {}

    fun startDiscovery()
    fun stopDiscovery()
    /**
     * Restarts discovery and clears the listed services at once: Android resolves a service only
     * when it is first found, so a receiver that re-advertises on a new port stays listed at the
     * old one until discovery restarts. Every service listed afterwards was resolved again.
     */
    fun refreshDiscovery()
    fun isPaired(service: MacService): Boolean
    fun forgetTrustedMac(service: MacService)
    /**
     * Reconnects to a paired Mac, or pairs first (publishing [pairingPrompt]) when it is new.
     * [connectTimeoutMillis] bounds only the TCP connect, not the handshake or pairing.
     */
    suspend fun connect(
        service: MacService,
        connectTimeoutMillis: Int = AndroidV2CarrierClient.CONNECT_TIMEOUT_MS,
    ): AndroidConnectResult
    suspend fun sendText(
        service: MacService,
        text: String,
        senderDisplayName: String,
        postPasteAction: CarrierPostPasteAction? = null,
    ): CarrierDeliveryReceipt?
    fun closeConnection(service: MacService? = null)

    /** When the live connection to [service] last received anything, or null when there is none. */
    fun lastHeardFrom(service: MacService): Long? = null
}

class AndroidCarrierRepositoryImpl(
    context: Context,
) : AndroidCarrierRepository {
    private val appContext = context.applicationContext
    private val prefs = appContext.getSharedPreferences("typecarrier", Context.MODE_PRIVATE)
    private val _services = MutableStateFlow(emptyList<MacService>())
    private val _discoveryError = MutableStateFlow<String?>(null)
    private val _discoveryPrecondition = MutableStateFlow(AndroidNetworkDiscoveryPreconditions.current(appContext))
    private val connections = AndroidConnectionPool()
    override val connectedServices: StateFlow<List<MacService>> = connections.connectedServices
    override val receiverTargets: StateFlow<Map<String, CarrierDeliveryTarget>> = connections.targets
    private var manualHostValue = ""
    private var manualPortValue = defaultCarrierPort.toString()
    private val trustStore = AndroidV2TrustStore(prefs, KeystoreSecretSealer())
    private val _pairingPrompt = MutableStateFlow<AndroidPairingPrompt?>(null)
    override val pairingPrompt: StateFlow<AndroidPairingPrompt?> = _pairingPrompt
    private val discovery = MacDiscovery(
        context = appContext,
        onServicesChanged = { services ->
            connections.refreshDisplayNames(services)
            _services.value = services
        },
        onError = {
            errorMessage = it
            _discoveryError.value = it
        },
    )
    private var errorMessage: String? = null
    /**
     * Keeps [discoveryPrecondition] current as Wi-Fi comes and goes. While this runs it is the only
     * source: re-reading the network list right after a loss can still report the lost Wi-Fi.
     */
    private val stopObservingNetworks = AndroidNetworkDiscoveryPreconditions.observe(appContext) {
        _discoveryPrecondition.value = it
    }

    override val services: StateFlow<List<MacService>> = _services
    override val discoveryError: StateFlow<String?> = _discoveryError
    override val discoveryPrecondition: StateFlow<AndroidDiscoveryPrecondition> = _discoveryPrecondition

    private val systemDeviceName: SystemDeviceName = SystemDeviceName.read(appContext)
    override val deviceName: String = systemDeviceName.name
    override val deviceNameIsGeneric: Boolean = systemDeviceName.isGeneric
    override val deviceNameIsTruncated: Boolean = systemDeviceName.isTruncated

    override val trustedMacs: List<MacService>
        get() = trustStore.pairedMacs().mapNotNull { mac ->
            val host = mac.host ?: return@mapNotNull null
            val port = mac.port ?: return@mapNotNull null
            MacService(name = mac.name, host = host, port = port, macID = mac.macID)
        }.sortedBy { it.name }

    override var manualHost: String
        get() = manualHostValue
        set(value) {
            manualHostValue = value.trim()
        }

    override var manualPort: String
        get() = manualPortValue
        set(value) {
            manualPortValue = value.filter(Char::isDigit).take(5)
        }

    override var senderDisplayName: String
        get() = DeviceNameLimit.limited(prefs.getString("sender_display_name", "") ?: "")
        set(value) {
            prefs.edit().putString("sender_display_name", DeviceNameLimit.limited(value)).apply()
        }

    override var disconnectedMacIDs: Set<String>
        get() = prefs.getStringSet("disconnected_mac_ids", emptySet()).orEmpty().toSet()
        set(value) {
            prefs.edit().putStringSet("disconnected_mac_ids", value).apply()
        }

    override var receiverOrder: List<String>
        get() = prefs.getString("receiver_order", null)?.split('\n')?.filter { it.isNotEmpty() }
            // Earlier versions kept when each receiver was last used; its order is the starting order.
            ?: prefs.getStringSet("receiver_last_used_at", emptySet()).orEmpty().mapNotNull { entry ->
                val separator = entry.lastIndexOf('\t')
                if (separator <= 0) return@mapNotNull null
                entry.substring(separator + 1).toLongOrNull()?.let { entry.substring(0, separator) to it }
            }.sortedByDescending { it.second }.map { it.first }
        set(value) {
            prefs.edit().putString("receiver_order", value.joinToString("\n")).remove("receiver_last_used_at").apply()
        }

    override var nearbyReceivers: NearbyReceivers
        get() = NearbyReceivers(
            // One string, not a set: the order says which are the oldest.
            acknowledged = prefs.getString("nearby_receivers_acknowledged", null).orEmpty().split('\n').filter { it.isNotEmpty() },
            hidden = prefs.getStringSet("nearby_receivers_hidden", emptySet()).orEmpty().mapNotNull { entry ->
                val separator = entry.indexOf('\t')
                if (separator <= 0) null else entry.substring(0, separator) to entry.substring(separator + 1)
            }.toMap(),
        )
        set(value) {
            prefs.edit()
                .putString("nearby_receivers_acknowledged", value.acknowledged.joinToString("\n"))
                .putStringSet("nearby_receivers_hidden", value.hidden.map { "${it.key}\t${it.value}" }.toSet())
                .apply()
        }

    override var launchesIntoInputMode: Boolean
        get() = prefs.getBoolean("launches_into_input_mode", false)
        set(value) {
            prefs.edit().putBoolean("launches_into_input_mode", value).apply()
        }

    override val hasStoredLaunchesIntoInputMode: Boolean
        get() = prefs.contains("launches_into_input_mode")

    override var appearance: AppAppearance
        get() = AppAppearance.fromStorage(prefs.getString("appearance", null))
        set(value) {
            prefs.edit().putString("appearance", value.storageValue).apply()
        }

    override var targetWhileTyping: TargetWhileTyping
        get() = TargetWhileTyping.fromStorage(prefs.getString("target_while_typing", null))
        set(value) {
            prefs.edit().putString("target_while_typing", value.storageValue).apply()
        }

    override var showsHideKeyboardButton: Boolean
        get() = prefs.getBoolean("shows_hide_keyboard_button", false)
        set(value) {
            prefs.edit().putBoolean("shows_hide_keyboard_button", value).apply()
        }

    override var inputSensingEnabled: Boolean
        get() = prefs.getBoolean("input_sensing_enabled", false)
        set(value) {
            prefs.edit().putBoolean("input_sensing_enabled", value).apply()
        }

    override fun setWatchesFocus(watches: Boolean) {
        connections.watchesFocus = watches
    }

    override var longPressSendsReturn: Boolean
        get() = prefs.getBoolean("long_press_sends_return", false)
        set(value) {
            prefs.edit().putBoolean("long_press_sends_return", value).apply()
        }

    override var sendWithReturnGesture: SendWithReturnGesture
        get() = SendWithReturnGesture.fromStorage(prefs.getString("send_with_return_gesture", null))
        set(value) {
            prefs.edit().putString("send_with_return_gesture", value.storageValue).apply()
        }

    override var showsKeepScreenOnToggle: Boolean
        get() = prefs.getBoolean("shows_keep_screen_on_toggle", false)
        set(value) {
            prefs.edit().putBoolean("shows_keep_screen_on_toggle", value).apply()
        }

    override var keepsScreenOn: Boolean
        get() = prefs.getBoolean("keeps_screen_on", false)
        set(value) {
            prefs.edit().putBoolean("keeps_screen_on", value).apply()
        }

    private val deviceID: String
        get() = prefs.getString("device_id", null) ?: UUID.randomUUID().toString().also {
            prefs.edit().putString("device_id", it).apply()
        }

    override fun startDiscovery() {
        refreshDiscoveryPrecondition()
        discovery.start()
    }

    override fun stopDiscovery() {
        discovery.stop()
    }

    override fun refreshDiscovery() {
        refreshDiscoveryPrecondition()
        discovery.stop()
        // Drop the old results now, so anything listed after this was resolved again.
        _services.value = emptyList()
        discovery.start()
    }

    override fun isPaired(service: MacService): Boolean = pairedMac(service) != null

    override fun forgetTrustedMac(service: MacService) {
        disconnectedMacIDs = disconnectedMacIDs - service.disconnectKey
        pairedMac(service)?.let { removePairing(it.macID) }
    }

    /** Paired again, it is a new receiver and goes last in the order. */
    private fun removePairing(macID: String) {
        trustStore.unpair(macID)
        receiverOrder = receiverOrder - macID
    }

    override suspend fun connect(service: MacService, connectTimeoutMillis: Int): AndroidConnectResult {
        val paired = pairedMac(service)
        val identity = try {
            identity()
        } catch (error: Exception) {
            throw CarrierUserFacingException(CarrierCopy.Sender.connectIdentityUnavailable)
        }
        val client = AndroidV2CarrierClient(service.host, service.port, identity, onClosed = connections::remove)
        var codeShown = false
        val outcome = try {
            client.connect(paired?.publicKeyBytes, connectTimeoutMillis) { code ->
                codeShown = true
                _pairingPrompt.value = AndroidPairingPrompt(macName = service.name, code = code)
            }
        } finally {
            _pairingPrompt.value = null
        }
        return when (outcome) {
            is AndroidV2CarrierClient.Outcome.Established -> {
                val peer = outcome.peer
                if (paired == null) {
                    trustStore.pair(
                        AndroidPairedMac(
                            macID = peer.deviceId,
                            name = peer.deviceName,
                            publicKey = AndroidPairedMac.encodeKey(peer.publicKey),
                            host = service.host,
                            port = service.port,
                        ),
                    )
                } else {
                    trustStore.recordConnection(peer.deviceId, peer.deviceName, service.host, service.port)
                }
                connections.addAuthenticated(service.copy(name = peer.deviceName, macID = peer.deviceId), client)
                AndroidConnectResult.Connected
            }
            is AndroidV2CarrierClient.Outcome.Closed -> {
                if (outcome.reason == null) {
                    return if (codeShown) {
                        AndroidConnectResult.PairingUnfinished(outcome.detail)
                    } else {
                        AndroidConnectResult.Unreachable(outcome.detail)
                    }
                }
                // The Mac removed this phone, or it was reset and now has a different key.
                val pairingRemoved = paired != null &&
                    (outcome.reason == CoreCloseReason.NOT_PAIRED || outcome.reason == CoreCloseReason.HANDSHAKE_FAILED)
                if (pairingRemoved) removePairing(paired!!.macID)
                AndroidConnectResult.Rejected(outcome.reason, pairingRemoved)
            }
        }
    }

    override suspend fun sendText(
        service: MacService,
        text: String,
        senderDisplayName: String,
        postPasteAction: CarrierPostPasteAction?,
    ): CarrierDeliveryReceipt? =
        connections.send(service, text, senderDisplayName.ifBlank { displayName }, postPasteAction)

    override fun lastHeardFrom(service: MacService): Long? = connections.lastReceivedAt(service)

    override fun closeConnection(service: MacService?) {
        if (service == null) connections.close() else connections.disconnect(service)
    }

    override fun close() {
        stopObservingNetworks?.invoke()
        discovery.stop()
        closeConnection()
    }

    private val displayName: String
        get() = senderDisplayName.ifBlank { deviceName }

    private fun refreshDiscoveryPrecondition() {
        if (stopObservingNetworks != null) return
        _discoveryPrecondition.value = AndroidNetworkDiscoveryPreconditions.current(appContext)
    }

    private fun identity(): CoreIdentity = CoreIdentity(
        staticPrivateKey = trustStore.identityKey(),
        deviceId = deviceID,
        deviceName = displayName,
        platform = CorePlatform.ANDROID,
        capabilities = listOf(CarrierEnvelope.CAPABILITY_SEND_TEXT, CarrierEnvelope.CAPABILITY_TARGET_WATCH),
    )

    /** Discovered Macs carry their ID; a manually entered address matches the last place a Mac answered. */
    private fun pairedMac(service: MacService): AndroidPairedMac? =
        trustStore.pairedMac(service.macID)
            ?: trustStore.pairedMacs().firstOrNull { service.macID == null && it.host == service.host && it.port == service.port }
}

fun manualService(host: String, port: String): MacService? {
    val cleanHost = host.trim()
    val cleanPort = port.toIntOrNull()
    if (cleanHost.isBlank() || cleanPort == null || cleanPort !in 1..65_535) {
        return null
    }
    return MacService(name = "手动输入的设备", host = cleanHost, port = cleanPort)
}

private const val defaultCarrierPort = 17642

/**
 * This phone's name as the system gives it: the one the person set under About phone, or the
 * maker and model when the system has none (then [isGeneric] is true). A name longer than a device
 * name may be is cut short ([isTruncated]).
 */
data class SystemDeviceName(val name: String, val isGeneric: Boolean, val isTruncated: Boolean = false) {
    companion object {
        fun read(context: Context): SystemDeviceName {
            val assigned = runCatching {
                Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME)
            }.getOrNull()?.trim().orEmpty()
            return if (assigned.isNotEmpty()) limited(assigned, isGeneric = false)
            else limited(modelName(), isGeneric = true)
        }

        fun limited(name: String, isGeneric: Boolean): SystemDeviceName =
            SystemDeviceName(DeviceNameLimit.limited(name), isGeneric, isTruncated = DeviceNameLimit.exceeds(name))

        fun modelName(): String {
            val manufacturer = Build.MANUFACTURER.orEmpty()
            val model = Build.MODEL.orEmpty()
            val name = if (model.lowercase(Locale.getDefault()).startsWith(manufacturer.lowercase(Locale.getDefault()))) {
                model
            } else {
                "$manufacturer $model"
            }
            return name.trim().ifBlank { "Android" }
        }
    }
}

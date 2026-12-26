package org.typecarrier.android.viewmodel

import org.typecarrier.android.domain.AppAppearance
import org.typecarrier.android.domain.TargetWhileTyping
import org.typecarrier.android.protocol.CarrierDeliveryTarget
import org.typecarrier.android.config.CarrierTiming
import java.io.File
import java.time.Instant
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import org.typecarrier.android.copy.CarrierCopy
import org.typecarrier.android.diagnostics.AndroidDiagnosticEvent
import org.typecarrier.android.diagnostics.AndroidDiagnosticLogStore
import org.typecarrier.android.domain.AndroidCarrierRecord
import org.typecarrier.android.domain.AndroidRecordKind
import org.typecarrier.android.domain.AndroidRecordStatus
import org.typecarrier.android.domain.CarrierPayloadPolicy
import org.typecarrier.android.domain.EditorAutosaveSchedule
import org.typecarrier.android.domain.EditorRecordLoad
import org.typecarrier.android.domain.EditorTextReplacementPolicy
import org.typecarrier.android.domain.NearbyReceivers
import org.typecarrier.android.domain.ReceiverOrder
import org.typecarrier.android.domain.SendTargetConfirmation
import org.typecarrier.android.domain.TextEditHistory
import org.typecarrier.android.protocol.CarrierDeliveryReceipt
import org.typecarrier.android.protocol.CarrierPostPasteAction
import org.typecarrier.android.storage.AndroidEditorAutosaveStore
import org.typecarrier.android.storage.AndroidRecordStore
import org.typecarrier.android.transport.AndroidCarrierRepository
import org.typecarrier.android.transport.AndroidConnectResult
import org.typecarrier.android.transport.CarrierConnectionClosedException
import org.typecarrier.android.transport.CarrierUserFacingException
import org.typecarrier.android.transport.AndroidPairingPrompt
import org.typecarrier.android.transport.AndroidV2CarrierClient
import org.typecarrier.android.transport.AndroidDiscoveryPrecondition
import org.typecarrier.android.transport.MacService
import org.typecarrier.android.transport.disconnectKey
import org.typecarrier.android.transport.matchesReceiver
import org.typecarrier.android.transport.manualService
import uniffi.carrier_core.CoreCloseReason
import org.typecarrier.android.domain.SendWithReturnGesture

data class AndroidComposerUiState(
    val text: String = "",
    val sendState: AndroidSendState = AndroidSendState.Idle,
    val connectionStatus: AndroidConnectionStatus = AndroidConnectionStatus.Searching,
    val headerStatusText: String = CarrierCopy.Sender.searchSearching,
    val connectionFailureMessage: String? = null,
    /** The last failed send, also after typing on; see [showsSendFailure]. */
    val sendFailureMessage: String? = null,
    /** Why the last connection failed, which decides the short title in the header. */
    val connectionFailureKind: AndroidConnectionFailureKind? = null,
    val canSend: Boolean = false,
    val canSaveDraft: Boolean = false,
    val canUndo: Boolean = false,
    val canRedo: Boolean = false,
    val draftCount: Int = 0,
    val records: List<AndroidCarrierRecord> = emptyList(),
    val drafts: List<AndroidCarrierRecord> = emptyList(),
    val outgoingHistory: List<AndroidCarrierRecord> = emptyList(),
    val services: List<MacService> = emptyList(),
    val connectedMacs: List<MacService> = emptyList(),
    val trustedMacs: List<MacService> = emptyList(),
    /** Paired computers the person disconnected; see [AndroidCarrierRepository.disconnectedMacIDs]. */
    val disconnectedMacIDs: Set<String> = emptySet(),
    /** Paired computers being connected in the background, by service ID. */
    val backgroundConnectingIDs: Set<String> = emptySet(),
    val selectedMac: MacService? = null,
    val manualHost: String = "",
    val manualPort: String = "17642",
    /** While pairing: the code to compare with the one the Mac shows. */
    val pairingPrompt: AndroidPairingPrompt? = null,
    val senderDisplayName: String = "",
    val launchesIntoInputMode: Boolean = false,
    val appearance: AppAppearance = AppAppearance.System,
    val targetWhileTyping: TargetWhileTyping = TargetWhileTyping.Button,
    val showsHideKeyboardButton: Boolean = false,
    /** Experimental input sensing: see [sendReadiness]. */
    val inputSensingEnabled: Boolean = false,
    /** Each connected receiver's front app or locked screen, by service ID. */
    val receiverTargets: Map<String, CarrierDeliveryTarget> = emptyMap(),
    val longPressSendsReturn: Boolean = false,
    val sendWithReturnGesture: SendWithReturnGesture = SendWithReturnGesture.LongPress,
    val showsKeepScreenOnToggle: Boolean = false,
    /** The toggle's own state; see [screenStaysOn] for whether the screen is actually kept on. */
    val keepsScreenOn: Boolean = false,
    val deviceName: String = "Android",
    /** The system gave no user-assigned name, so [deviceName] is only the model. */
    val deviceNameIsGeneric: Boolean = false,
    /** The system's name was too long, so [deviceName] is cut short. */
    val deviceNameIsTruncated: Boolean = false,
    val canConnect: Boolean = false,
    val isBusy: Boolean = false,
    val discoveryPrecondition: AndroidDiscoveryPrecondition = AndroidDiscoveryPrecondition.Available,
    val diagnostics: List<AndroidDiagnosticEvent> = emptyList(),
    /** True after discovery ran out without a connection and was stopped until the person retries. */
    val searchTimedOut: Boolean = false,
    /** What the person decided about unpaired computers nearby. */
    val nearbyReceivers: NearbyReceivers = NearbyReceivers(),
    /**
     * This search ran its full time without a paired computer connecting. It goes on while other
     * computers are listed, which are offered from then on; see [pairingOffer].
     */
    val pairedSearchEnded: Boolean = false,
    /** A send waiting for the person to confirm which receiver it goes to (see SendTargetConfirmation). */
    val targetConfirmation: AndroidTargetConfirmation? = null,
    /** A record waiting for the person to choose what happens to the text already in the editor. */
    val recordToLoad: AndroidRecordLoad? = null,
    /** A draft could not be saved because there are already as many as allowed. */
    val showsDraftsFull: Boolean = false,
)

/** [editorText] is the text in the editor when asked. */
data class AndroidRecordLoad(val record: AndroidCarrierRecord, val editorText: String)

data class AndroidTargetConfirmation(val pressesReturn: Boolean)

/** Whether the text would land, marked on the send button while input sensing is on. */
enum class AndroidSendReadiness { WillLand, Unsure, WontLand }

/**
 * Why connecting failed, from the person's point of view: what they should check differs.
 */
enum class AndroidConnectionFailureKind {
    /**
     * The receiver could not be found on the local network (the phone left the network, the
     * receiver is on another one, or it is not running): check both are on the same LAN.
     */
    NotFound,
    /** The receiver is on the network but did not accept the connection: check the receiver. */
    Unreachable,
    /** The receiver answered and refused (pairing rejected, removed, incompatible, …). */
    Refused,
}

/**
 * A one-line notice for an operation that just succeeded. [highlight] is the part of [text] to
 * stress (the device a send was delivered to): bold, in the ok level's soft green, like iOS.
 * [app] is the app the text went to, shown after [text] as its badge and name.
 */
data class AndroidOperationNotice(val text: String, val highlight: String? = null, val app: String? = null)

sealed interface AndroidSendState {
    data object Idle : AndroidSendState
    data object Sending : AndroidSendState
    data class Failed(val message: String) : AndroidSendState
}

private val AndroidComposerUiState.discoveredUnpairedMacs: List<MacService>
    get() = services.filter { service -> trustedMacs.none { it.matchesReceiver(service) } }

/** Computers nearby this phone has not paired with, without those the person chose not to see. */
val AndroidComposerUiState.nearbyUnpairedMacs: List<MacService>
    get() = nearbyReceivers.visible(discoveredUnpairedMacs) { it.disconnectKey }

/** The ones the person has not been told about yet. */
val AndroidComposerUiState.newNearbyMacs: List<MacService>
    get() = nearbyReceivers.new(discoveredUnpairedMacs) { it.disconnectKey }

/** Hidden computers by receiver ID and name, in name order. */
val AndroidComposerUiState.hiddenNearbyMacs: List<Pair<String, String>>
    get() = nearbyReceivers.hidden.toList()
        .filter { (id, _) -> trustedMacs.none { it.disconnectKey == id } }
        .sortedWith(compareBy({ it.second }, { it.first }))

/** Announced on the connection box while connected; without a connection the box offers them instead. */
val AndroidComposerUiState.announcesNewReceivers: Boolean
    get() = connectionStatus == AndroidConnectionStatus.Connected && newNearbyMacs.isNotEmpty()

/** What the home capsule offers instead of a plain status while nothing is connected. */
sealed interface AndroidPairingOffer {
    /** Computers nearby that can be paired. */
    data class Nearby(val macs: List<MacService>) : AndroidPairingOffer
    /** Nothing found, and this phone has never paired: the way to the connections page. */
    data object ConnectionsPage : AndroidPairingOffer
}

/**
 * Same rule as iOS: a phone that has paired computers looks for those first, and offers others
 * only once that search is over.
 */
val AndroidComposerUiState.pairingOffer: AndroidPairingOffer?
    get() {
        if (connectionStatus == AndroidConnectionStatus.Connected || connectionStatus == AndroidConnectionStatus.Connecting) return null
        val hasPaired = trustedMacs.isNotEmpty()
        if (connectionStatus == AndroidConnectionStatus.Searching && hasPaired && !pairedSearchEnded) return null
        val nearby = nearbyUnpairedMacs
        return when {
            nearby.isNotEmpty() -> AndroidPairingOffer.Nearby(nearby)
            searchTimedOut && !hasPaired -> AndroidPairingOffer.ConnectionsPage
            else -> null
        }
    }

/** [connectionFailureMessage] is the result of a send, not the reason there is no connection. */
val AndroidComposerUiState.showsSendFailure: Boolean
    get() = connectionFailureMessage != null && sendFailureMessage == connectionFailureMessage

/** The selected receiver's front app or locked screen, while it is connected and has reported one. */
val AndroidComposerUiState.deliveryTarget: CarrierDeliveryTarget?
    get() = selectedMac?.takeIf { connectionStatus == AndroidConnectionStatus.Connected }?.let { receiverTargets[it.id] }

/** Only beside a send that can happen, and only with input sensing on (as on iOS). */
val AndroidComposerUiState.sendReadiness: AndroidSendReadiness?
    get() {
        if (!inputSensingEnabled || !canSend) return null
        return when (deliveryTarget?.state ?: return null) {
            CarrierDeliveryTarget.State.Editable -> AndroidSendReadiness.WillLand
            CarrierDeliveryTarget.State.Unknown -> AndroidSendReadiness.Unsure
            CarrierDeliveryTarget.State.NotEditable,
            CarrierDeliveryTarget.State.SecureField,
            CarrierDeliveryTarget.State.Locked,
            -> AndroidSendReadiness.WontLand
        }
    }

/**
 * Why a send to the selected receiver would not land, when input sensing knows for sure: the
 * confirmation says why and its first button sends anyway (as on iOS).
 */
val AndroidComposerUiState.wontLandReason: CarrierDeliveryTarget.State?
    get() = deliveryTarget?.state?.takeIf { sendReadiness == AndroidSendReadiness.WontLand }

/** The screen is kept on only while its toggle is both shown on the home screen and switched on. */
val AndroidComposerUiState.screenStaysOn: Boolean
    get() = showsKeepScreenOnToggle && keepsScreenOn

/** The header's retry button shows only while nothing is connected and no send is running (as on iOS). */
val AndroidComposerUiState.canRetryFromHeader: Boolean
    get() = connectionStatus != AndroidConnectionStatus.Connected && sendState != AndroidSendState.Sending

enum class AndroidConnectionStatus {
    Idle,
    Searching,
    Connecting,
    Connected,
}

class AndroidComposerViewModel(
    private val repository: AndroidCarrierRepository,
    private val recordStore: AndroidRecordStore,
    private val diagnosticLogStore: AndroidDiagnosticLogStore,
    private val scope: CoroutineScope,
    private val searchTimeoutMillis: Long = SEARCH_TIMEOUT_MILLIS,
    /** Reconnecting a lost receiver is bounded like any search. */
    private val reconnectWindowMillis: Long = searchTimeoutMillis,
    private val reconnectBackoffMillis: List<Long> = RECONNECT_BACKOFF_MILLIS,
    private val silentReconnectGraceMillis: Long = SILENT_RECONNECT_GRACE_MILLIS,
    private val backgroundDisconnectGraceMillis: Long = BACKGROUND_DISCONNECT_GRACE_MILLIS,
    /** The editor text on disk, restored at launch after the app was killed or crashed. */
    private val editorAutosaveStore: AndroidEditorAutosaveStore? = null,
    private val editorAutosaveSchedule: EditorAutosaveSchedule = EditorAutosaveSchedule(),
    /** Monotonic milliseconds, for when the editor text is due to be saved and sends were confirmed. */
    private val nowMillis: () -> Long = { System.nanoTime() / 1_000_000 },
    sendTargetConfirmationIdleMillis: Long = SEND_TARGET_CONFIRMATION_IDLE_MILLIS,
) {
    private val sendTargetConfirmation = SendTargetConfirmation(sendTargetConfirmationIdleMillis)

    companion object {
        private const val maximumDraftCount = 99
        const val SEARCH_TIMEOUT_MILLIS = CarrierTiming.SEARCH_TIMEOUT_MILLIS
        const val SEND_TARGET_CONFIRMATION_IDLE_MILLIS = CarrierTiming.SEND_TARGET_CONFIRMATION_IDLE_MILLIS
        /** Wait before each redial of a paired receiver; the last value repeats (Configs/timing.toml). */
        val RECONNECT_BACKOFF_MILLIS: List<Long> = CarrierTiming.RECONNECT_BACKOFF_MILLIS
        /** Established connections survive this long in the background, then all close. */
        const val BACKGROUND_DISCONNECT_GRACE_MILLIS = CarrierTiming.BACKGROUND_DISCONNECT_GRACE_MILLIS
        /**
         * TCP connect timeout for the first attempt at a paired receiver's last known address.
         * A stale port is refused at once; a short timeout keeps a gone host from stalling the
         * re-resolve that follows (the iPhone does the same with its cached address).
         */
        const val CACHED_ADDRESS_CONNECT_TIMEOUT_MILLIS = CarrierTiming.CACHED_ADDRESS_CONNECT_TIMEOUT_MILLIS.toInt()
        /**
         * A reconnect the person did not ask for (the receiver dropped, the connection went stale
         * in the background, a send found it closed) keeps showing "connected" this long; only a
         * slower one shows "reconnecting", and only a failed one shows "disconnected".
         */
        const val SILENT_RECONNECT_GRACE_MILLIS = CarrierTiming.SILENT_RECONNECT_GRACE_MILLIS
        /**
         * A live connection hears from the receiver at least every ~10 s (the core pings after 10 s
         * of silence and closes after 25 s). Silence longer than this means the app was frozen in
         * the background and the connection may be gone, so it is repaired on return.
         */
        const val STALE_CONNECTION_MILLIS = CarrierTiming.STALE_CONNECTION_MILLIS
        const val SEARCH_TIMED_OUT_TITLE = CarrierCopy.Sender.searchTimedOutTitle
        const val SEARCH_TIMED_OUT_MESSAGE = CarrierCopy.Sender.searchTimedOut

        /** A notice waits this long for the home screen to show it, then is dropped as stale. */
        private const val NOTICE_WAIT_MILLIS = 2_000L

        /** The short header title for a failed connection. */
        fun connectionFailureTitle(kind: AndroidConnectionFailureKind?): String = when (kind) {
            AndroidConnectionFailureKind.NotFound -> CarrierCopy.Sender.searchTimedOutTitle
            AndroidConnectionFailureKind.Unreachable, AndroidConnectionFailureKind.Refused, null -> "连接失败"
        }
    }

    private var searchTimeoutJob: Job? = null
    private var searchHolds = 0

    private val textHistory = TextEditHistory()
    /** The draft or sent record the editor text was loaded from. */
    private var editorOrigin: AndroidCarrierRecord? = null
    /** False once another text was loaded during a send: its receipt must not clear that text. */
    private var pendingSendClearsEditor = true
    private var connectedMac: MacService? = null
    private var autoConnectAttemptedServiceIDs: Set<String> = emptySet()
    private var autoSelectedServiceID: String? = null
    /** Paired computers being connected in the background (see connectOtherPairedMacs), by service ID. */
    private val backgroundDials = mutableSetOf<String>()
    /** Background connects already tried while the computer stayed listed; tried again when it reappears or drops. */
    private var backgroundAttemptedIDs: Set<String> = emptySet()
    private var lastConnectedIDs: Set<String> = emptySet()
    private var lastServicesDiagnosticSignature: String? = null
    private var lastDiscoveryError: String? = null
    private var appInForeground = true
    /** The person disconnected on purpose; a dropped connection is then not repaired. */
    private var userDisconnected = false
    /** A silent reconnect is running: connection changes must not flip the shown status meanwhile. */
    private var repairInProgress = false
    private var repairJob: Job? = null
    /** The quiet repair ran past its grace period, so its progress is shown in the header. */
    private var repairShown = false
    /** The connection dropped while the app was in the background; repair it on return. */
    private var repairOnResume = false
    /** When the app went to the background (System.nanoTime), or null while it is visible. */
    private var backgroundEnteredAtNanos: Long? = null
    private var backgroundDisconnectJob: Job? = null
    /** Redials of paired computers that dropped, by service ID (see redialAfterDrop). */
    private val redialJobs = mutableMapOf<String, Job>()

    private val _uiState = MutableStateFlow(
        AndroidComposerUiState(
            manualHost = repository.manualHost,
            manualPort = repository.manualPort,
            senderDisplayName = repository.senderDisplayName,
            launchesIntoInputMode = repository.launchesIntoInputMode,
            appearance = repository.appearance,
            targetWhileTyping = repository.targetWhileTyping,
            showsHideKeyboardButton = repository.showsHideKeyboardButton,
            inputSensingEnabled = repository.inputSensingEnabled,
            longPressSendsReturn = repository.longPressSendsReturn,
            sendWithReturnGesture = repository.sendWithReturnGesture,
            showsKeepScreenOnToggle = repository.showsKeepScreenOnToggle,
            keepsScreenOn = repository.keepsScreenOn,
            deviceName = repository.deviceName,
            deviceNameIsGeneric = repository.deviceNameIsGeneric,
            deviceNameIsTruncated = repository.deviceNameIsTruncated,
            records = recordStore.records,
            drafts = recordStore.drafts,
            outgoingHistory = recordStore.outgoingHistory,
            draftCount = recordStore.drafts.size,
            discoveryPrecondition = repository.discoveryPrecondition.value,
            diagnostics = diagnosticLogStore.recent(),
            trustedMacs = repository.trustedMacs,
            disconnectedMacIDs = repository.disconnectedMacIDs,
            nearbyReceivers = repository.nearbyReceivers,
            // Whatever was in the editor when the app was killed or crashed.
            text = editorAutosaveStore?.savedText.orEmpty(),
        ).let { if (it.text.isEmpty()) it else it.withDerivedValues(repository) },
    )
    val uiState: StateFlow<AndroidComposerUiState> = _uiState

    private val latestNotice = MutableSharedFlow<Pair<Long, AndroidOperationNotice>>(replay = 1, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    /**
     * One-line notices for an operation that just succeeded (sent, draft saved), shown above the
     * footer for a moment. The send button itself only ever reads 发送 or 发送中. The latest one is
     * replayed, because loading a record happens just before the home screen is back to show it.
     */
    val operationNotices: Flow<AndroidOperationNotice> = latestNotice
        .filter { (at, _) -> nowMillis() - at < NOTICE_WAIT_MILLIS }
        .map { it.second }

    private fun notify(notice: AndroidOperationNotice) {
        latestNotice.tryEmit(nowMillis() to notice)
    }

    /** A paired computer is never new or hidden, also after its pairing is removed. */
    private val pairedReceiversJob: Job = scope.launch {
        _uiState.map { state -> state.trustedMacs.map { it.disconnectKey } }.distinctUntilChanged().collect { ids ->
            updateNearbyReceivers { it.paired(ids) }
        }
    }

    private var editorAutosaveJob: Job? = null
    /** Every change to the editor text, from typing or not, schedules a save. */
    private val editorTextJob: Job = scope.launch {
        _uiState.map { it.text }.distinctUntilChanged().drop(1).collect { scheduleEditorTextSave(it) }
    }

    private val servicesJob: Job = scope.launch {
        repository.services.collect { services ->
            recordServicesDiagnostic(services)
            val trustedMacs = repository.trustedMacs
            autoConnectAttemptedServiceIDs = autoConnectAttemptedServiceIDs.intersect(services.map { it.id }.toSet())
            backgroundAttemptedIDs = backgroundAttemptedIDs.intersect(services.map { it.id }.toSet())
            var autoConnectTarget: MacService? = null
            var autoSelectedTarget: MacService? = null
            _uiState.update { current ->
                val currentSelected = current.selectedMac?.let { selected ->
                    services.firstOrNull { it.id == selected.id } ?: selected
                }
                autoConnectTarget = autoConnectTarget(services = services, current = current, selected = currentSelected)
                val selected = currentSelected ?: autoSelectTarget(services = services, current = current)
                if (currentSelected == null) {
                    autoSelectedTarget = selected
                    autoSelectedServiceID = selected?.id
                }
                current.copy(
                    services = services,
                    trustedMacs = trustedMacs,
                    selectedMac = selected,
                    // While connecting (which may restart discovery), keep showing the connection progress.
                    connectionStatus = if (connectedMac != null || current.searchTimedOut || current.isBusy || repairInProgress) current.connectionStatus else if (selected == null) AndroidConnectionStatus.Searching else AndroidConnectionStatus.Idle,
                    headerStatusText = when {
                        connectedMac != null || current.searchTimedOut || current.isBusy || repairInProgress -> current.headerStatusText
                        selected != null -> selected.name
                        services.isEmpty() -> "未发现设备"
                        // Still looking for this phone's own computers, or only hidden ones around.
                        candidateTargets(services).isEmpty() -> CarrierCopy.Sender.searchSearching
                        else -> "发现 ${services.size} 台设备"
                    },
                ).withDerivedValues(repository)
            }
            autoSelectedTarget?.let { service ->
                recordDiagnostic("discovery.autoSelected", "Selected sole discovered Mac ${service.name}.")
            }
            connectOtherPairedMacs(except = autoConnectTarget?.id)
            autoConnectTarget?.let { service ->
                autoConnectAttemptedServiceIDs = autoConnectAttemptedServiceIDs + service.id
                connectToService(service)
            }
        }
    }

    private val connectionsJob: Job = scope.launch {
        repository.connectedServices.collect { connected ->
            rememberInOrder(connected)
            val previous = connectedMac
            var dropped: MacService? = null
            val lost = lastConnectedIDs - connected.map { it.id }.toSet()
            lastConnectedIDs = connected.map { it.id }.toSet()
            _uiState.update { current ->
                val holdsStatus = current.isBusy || repairInProgress
                // Like iOS: the target is the first connected computer in the person's order, so
                // one that dropped is the target again once it is back (see ReceiverOrder). Not
                // while the person has disconnected the target themselves.
                val chosen = current.selectedMac?.takeIf { selected ->
                    userDisconnected || connected.any { it.id == selected.id }
                }
                val preferred = firstInOrder(connected)
                val takesOver = chosen != null && preferred != null && preferred.id != chosen.id &&
                    connected.any { it.id == chosen.id }
                val adopted = preferred?.takeIf { !holdsStatus && (chosen == null || takesOver) }
                if (adopted != null) autoSelectedServiceID = null
                connectedMac = connected.firstOrNull { it.id == (adopted ?: current.selectedMac)?.id }
                val selected = connectedMac ?: current.selectedMac
                // The selected paired receiver went away without the person asking: keep showing it
                // as connected and repair the connection quietly (see repairSilently).
                dropped = previous?.takeIf {
                    connectedMac == null && !holdsStatus && !userDisconnected && !isUserDisconnected(it) &&
                        it.id == current.selectedMac?.id && repository.isPaired(it)
                }
                current.copy(
                    connectedMacs = connected,
                    selectedMac = selected,
                    trustedMacs = repository.trustedMacs,
                    connectionStatus = if (holdsStatus || dropped != null) current.connectionStatus else if (connectedMac != null) {
                        AndroidConnectionStatus.Connected
                    } else if (selected != null) AndroidConnectionStatus.Idle else current.connectionStatus,
                    headerStatusText = if (dropped != null) current.headerStatusText else selected?.name ?: current.headerStatusText,
                ).withDerivedValues(repository)
            }
            // A paired computer dropped: dial it again on the shared backoff, as iOS does for every
            // paired receiver. The selected one is repaired by repairSilently instead when it applies.
            backgroundAttemptedIDs = backgroundAttemptedIDs - lost
            lost.forEach(::redialAfterDrop)
            dropped?.let { service ->
                if (appInForeground) {
                    repairSilently(service, "dropped")
                } else {
                    repairOnResume = true
                    recordDiagnostic("connection.droppedInBackground", "${service.name} dropped; repairing when the app returns.")
                }
            }
        }
    }

    private val receiverTargetsJob: Job = scope.launch {
        repository.receiverTargets.collect { targets ->
            _uiState.update { it.copy(receiverTargets = targets) }
        }
    }

    /**
     * Like iOS: a fresh install opens with the full header so the name shows; once a computer has
     * connected, later launches go straight to typing, unless the person set this themselves.
     */
    private val firstConnectionJob: Job = scope.launch {
        repository.connectedServices.collect { connected ->
            if (connected.isNotEmpty() && !repository.hasStoredLaunchesIntoInputMode) {
                repository.launchesIntoInputMode = true
                _uiState.update { it.copy(launchesIntoInputMode = true) }
                recordDiagnostic("settings.launchesIntoInputMode.adopted", "First connection; launching into input mode from now on.")
            }
        }
    }

    private val pairingPromptJob: Job = scope.launch {
        repository.pairingPrompt.collect { prompt ->
            _uiState.update { it.copy(pairingPrompt = prompt) }
            prompt?.let { recordDiagnostic("pairing.codeShown", "Comparing a pairing code with ${it.macName}.") }
        }
    }

    private val discoveryErrorJob: Job = scope.launch {
        repository.discoveryError.collect { message ->
            if (!message.isNullOrBlank() && message != lastDiscoveryError) {
                lastDiscoveryError = message
                recordDiagnostic("discovery.error", message)
            }
        }
    }

    private val discoveryPreconditionJob: Job = scope.launch {
        repository.discoveryPrecondition.collect { precondition ->
            val previous = _uiState.value.discoveryPrecondition
            _uiState.update { it.copy(discoveryPrecondition = precondition) }
            if (precondition != previous) {
                recordDiagnostic("network.precondition", precondition.diagnosticMessage)
            }
            if (precondition == AndroidDiscoveryPrecondition.Available && previous != AndroidDiscoveryPrecondition.Available) {
                reconnectAfterNetworkReturned()
            }
        }
    }

    /** The phone is back on Wi-Fi or wired LAN: reconnect a paired receiver that was not found. */
    private fun reconnectAfterNetworkReturned() {
        val state = _uiState.value
        val target = state.selectedMac ?: return
        val lostWithNetwork = state.connectionStatus == AndroidConnectionStatus.Idle &&
            state.connectionFailureKind == AndroidConnectionFailureKind.NotFound
        if (!lostWithNetwork || !appInForeground || state.isBusy || repairInProgress || userDisconnected ||
            isUserDisconnected(target) || !repository.isPaired(target)
        ) {
            return
        }
        recordDiagnostic("network.returned", "Local network is back; reconnecting to ${target.name}.")
        scope.launch { connectToService(target) }
    }

    fun start() {
        repository.startDiscovery()
        scheduleSearchTimeout(searchTimeoutMillis)
        recordDiagnostic("app.start", "Android sender started.")
    }

    fun refreshDiscovery() {
        repository.refreshDiscovery()
        scheduleSearchTimeout(searchTimeoutMillis)
        _uiState.update {
            it.copy(
                connectionStatus = if (connectedMac != null) AndroidConnectionStatus.Connected else AndroidConnectionStatus.Searching,
                headerStatusText = connectedMac?.name ?: CarrierCopy.Sender.searchSearching,
                connectionFailureMessage = null,
                searchTimedOut = false,
                pairedSearchEnded = false,
            ).withDerivedValues(repository)
        }
        recordDiagnostic("discovery.refresh", "Restarted Mac discovery.")
    }

    /**
     * Same rule as iOS: stop discovery (and its Wi-Fi multicast lock) at once, keep established
     * connections for [backgroundDisconnectGraceMillis], then close them all so the receivers see
     * the phone leave right away. They are reconnected quietly when the app returns.
     */
    fun handleAppEnteredBackground() {
        saveEditorTextNow()
        appInForeground = false
        updateFocusWatch()
        backgroundEnteredAtNanos = System.nanoTime()
        cancelSearchTimeout()
        repository.stopDiscovery()
        backgroundDisconnectJob?.cancel()
        backgroundDisconnectJob = scope.launch {
            delay(backgroundDisconnectGraceMillis)
            disconnectForBackground()
        }
        recordDiagnostic(
            "app.backgroundDiscoveryStopped",
            "Stopped Mac discovery in background; disconnecting after $backgroundDisconnectGraceMillis ms.",
        )
    }

    /**
     * Closes every connection after the background grace. A frozen process runs this late, on
     * return; handleAppBecameActive then calls it before showing anything. Not while sending.
     */
    private fun disconnectForBackground() {
        backgroundDisconnectJob = null
        if (repository.connectedServices.value.isEmpty() || _uiState.value.isBusy) return
        // The selected receiver is repaired quietly on return, like a drop in the background.
        if (connectedMac != null) repairOnResume = true
        repository.closeConnection(null)
        recordDiagnostic("app.backgroundDisconnected", "Closed connections after $backgroundDisconnectGraceMillis ms in background.")
    }

    /** Keeps discovering until the matching [endSearchHold]; restarts a search that timed out. */
    fun beginSearchHold() {
        searchHolds += 1
        cancelSearchTimeout()
        // Opening the devices page tries again any paired computer that failed to connect.
        backgroundAttemptedIDs = emptySet()
        connectOtherPairedMacs()
        if (_uiState.value.searchTimedOut) {
            refreshDiscovery()
            cancelSearchTimeout()
        }
    }

    fun endSearchHold() {
        searchHolds = (searchHolds - 1).coerceAtLeast(0)
        if (searchHolds == 0 && !_uiState.value.searchTimedOut) {
            scheduleSearchTimeout(searchTimeoutMillis)
        }
    }

    private fun scheduleSearchTimeout(timeoutMillis: Long) {
        searchTimeoutJob?.cancel()
        if (searchHolds > 0) {
            searchTimeoutJob = null
            return
        }
        searchTimeoutJob = scope.launch {
            delay(timeoutMillis)
            searchTimeoutJob = null
            handleSearchTimeout(timeoutMillis)
        }
    }

    private fun cancelSearchTimeout() {
        searchTimeoutJob?.cancel()
        searchTimeoutJob = null
    }

    private fun handleSearchTimeout(timeoutMillis: Long) {
        val state = _uiState.value
        if (connectedMac != null || state.isBusy || state.pairingPrompt != null || searchHolds > 0 || repository.nearbyReceivers.visible(state.services) { it.disconnectKey }.isNotEmpty()) {
            // Connected, connecting, pairing, or computers are listed for the person to pick:
            // "not found" would be wrong, so look again later instead.
            if (connectedMac == null && !state.isBusy) _uiState.update { it.copy(pairedSearchEnded = true) }
            scheduleSearchTimeout(searchTimeoutMillis)
            return
        }
        repository.stopDiscovery()
        _uiState.update {
            it.copy(
                connectionStatus = AndroidConnectionStatus.Idle,
                headerStatusText = SEARCH_TIMED_OUT_TITLE,
                connectionFailureMessage = SEARCH_TIMED_OUT_MESSAGE,
                searchTimedOut = true,
            ).withDerivedValues(repository)
        }
        recordDiagnostic("discovery.timeout", "Nothing connected within ${timeoutMillis} ms; stopped discovery.")
    }

    fun handleAppBecameActive() {
        backgroundDisconnectJob?.cancel()
        backgroundDisconnectJob = null
        val awayMillis = backgroundEnteredAtNanos?.let { (System.nanoTime() - it) / 1_000_000 }
        backgroundEnteredAtNanos = null
        if (awayMillis != null && awayMillis >= backgroundDisconnectGraceMillis) {
            // The grace ran out while the process was frozen: close now, then reconnect below.
            disconnectForBackground()
        }
        appInForeground = true
        updateFocusWatch()
        val state = _uiState.value
        repository.startDiscovery()
        scheduleSearchTimeout(searchTimeoutMillis)
        if (state.isBusy || repairInProgress) {
            return
        }
        if (state.connectionStatus == AndroidConnectionStatus.Connected) {
            repairIfStale(connectedMac ?: state.selectedMac)
            connectOtherPairedMacs()
            return
        }
        _uiState.update { it.copy(searchTimedOut = false, pairedSearchEnded = false, connectionFailureMessage = null).withDerivedValues(repository) }

        connectOtherPairedMacs()
        val trustedSelectedMac = state.selectedMac?.takeIf { repository.isPaired(it) && !isUserDisconnected(it) }
        if (trustedSelectedMac != null) {
            recordDiagnostic(
                "app.foregroundTrustedReconnect",
                "Reconnecting to ${trustedSelectedMac.name} after app became active.",
            )
            scope.launch {
                connectToService(trustedSelectedMac)
            }
            return
        }

        repository.refreshDiscovery()
        _uiState.update {
            it.copy(
                connectionStatus = AndroidConnectionStatus.Searching,
                headerStatusText = CarrierCopy.Sender.searchSearching,
                connectionFailureMessage = null,
            ).withDerivedValues(repository)
        }
        recordDiagnostic("app.foregroundDiscoveryRefresh", "Restarted Mac discovery after app became active.")
    }

    fun selectMac(service: MacService) {
        if (_uiState.value.isBusy) return
        userDisconnected = false
        connectedMac = repository.connectedServices.value.firstOrNull { it.id == service.id }
        autoSelectedServiceID = null
        // Pairing also comes through here: a new computer goes last, as on iOS.
        if (repository.isPaired(service)) {
            setReceiverOrder(
                ReceiverOrder.picking(
                    repository.receiverOrder,
                    service.disconnectKey,
                    repository.connectedServices.value.map { it.disconnectKey },
                ),
            )
        }
        sendTargetConfirmation.confirm(service.id, _uiState.value.connectedMacs.map { it.id }, nowMillis())
        _uiState.update {
            it.copy(
                selectedMac = service,
                connectionStatus = if (connectedMac != null) AndroidConnectionStatus.Connected else AndroidConnectionStatus.Idle,
                headerStatusText = service.name,
                connectionFailureMessage = null,
            ).withDerivedValues(repository)
        }
    }

    fun disconnectSelectedMac() {
        if (_uiState.value.isBusy) return
        userDisconnected = true
        _uiState.value.selectedMac?.let(repository::closeConnection)
        connectedMac = null
        _uiState.update {
            it.copy(connectionStatus = AndroidConnectionStatus.Idle).withDerivedValues(repository)
        }
    }

    /** Starts pairing with a computer found nearby; the comparison code shows on the devices page. */
    fun pair(service: MacService) {
        if (_uiState.value.isBusy) return
        setUserDisconnected(service, false)
        selectMac(service)
        connect()
    }

    /**
     * Connects a paired computer the person disconnected earlier. It becomes the target only when
     * nothing else is connected, like a computer that connects on its own.
     */
    fun reconnect(service: MacService) {
        if (_uiState.value.isBusy) return
        setUserDisconnected(service, false)
        val live = _uiState.value.services.firstOrNull { it.matchesReceiver(service) } ?: service
        if (connectedMac == null) {
            pair(live)
        } else {
            backgroundAttemptedIDs = backgroundAttemptedIDs - live.id
            connectOtherPairedMacs()
        }
    }

    /** Closes the connection to a paired computer and keeps it closed until [reconnect]. Pairing stays. */
    fun disconnect(service: MacService) {
        if (_uiState.value.isBusy) return
        setUserDisconnected(service, true)
        val wasSelected = _uiState.value.selectedMac?.matchesReceiver(service) == true
        dropConnections(service, wasSelected)
        recordDiagnostic("connection.userDisconnect", "target=${service.name} macID=${service.macID ?: "unknown"}")
    }

    private fun updateNearbyReceivers(change: (NearbyReceivers) -> NearbyReceivers) {
        val current = repository.nearbyReceivers
        val next = change(current)
        if (next == current) return
        repository.nearbyReceivers = next
        _uiState.update { it.copy(nearbyReceivers = next) }
    }

    /** The person saw the new computers: no longer announced, but still listed. */
    fun acknowledgeNearbyMacs() {
        val ids = _uiState.value.newNearbyMacs.map { it.disconnectKey }
        updateNearbyReceivers { it.acknowledging(ids) }
    }

    /** Never list, offer or announce [service] again until [unhideNearbyMac]. */
    fun hideNearbyMac(service: MacService) {
        updateNearbyReceivers { it.hiding(service.disconnectKey, service.name) }
        val state = _uiState.value
        // It may have been picked on its own as the only computer around.
        if (connectedMac == null && !state.isBusy && state.selectedMac?.matchesReceiver(service) == true && !repository.isPaired(service)) {
            autoSelectedServiceID = null
            _uiState.update {
                it.copy(
                    selectedMac = null,
                    connectionStatus = AndroidConnectionStatus.Searching,
                    headerStatusText = CarrierCopy.Sender.searchSearching,
                    connectionFailureMessage = null,
                    connectionFailureKind = null,
                ).withDerivedValues(repository)
            }
        }
    }

    fun unhideNearbyMac(id: String) {
        updateNearbyReceivers { it.unhiding(id) }
    }

    private fun isUserDisconnected(service: MacService): Boolean =
        service.disconnectKey in repository.disconnectedMacIDs

    private fun firstInOrder(connected: List<MacService>): MacService? =
        ReceiverOrder.first(connected, repository.receiverOrder) { it.disconnectKey }

    private fun rememberInOrder(connected: List<MacService>) =
        setReceiverOrder(ReceiverOrder.adding(repository.receiverOrder, connected.map { it.disconnectKey }))

    private fun setReceiverOrder(order: List<String>) {
        if (order != repository.receiverOrder) repository.receiverOrder = order
    }

    /**
     * The target does not change while connecting, repairing or sending; once that is over, a
     * computer earlier in the person's order that connected meanwhile becomes the target.
     */
    private fun adoptFirstInOrder() {
        val state = _uiState.value
        val current = connectedMac ?: return
        if (state.isBusy || repairInProgress || userDisconnected) return
        val connected = repository.connectedServices.value
        if (connected.none { it.id == current.id }) return
        val first = firstInOrder(connected)?.takeIf { it.id != current.id } ?: return
        connectedMac = first
        autoSelectedServiceID = null
        _uiState.update {
            it.copy(
                selectedMac = first,
                connectionStatus = AndroidConnectionStatus.Connected,
                headerStatusText = first.name,
            ).withDerivedValues(repository)
        }
    }

    /** Every change of the target, for tracing why a send asked or where it went. */
    private val targetChangesJob: Job = scope.launch {
        _uiState.map { it.selectedMac }.distinctUntilChanged { old, new -> old?.id == new?.id }.collect { target ->
            recordDiagnostic("target.changed", "to=${target?.name ?: "none"} order=${repository.receiverOrder.joinToString(",")}")
        }
    }

    private fun setUserDisconnected(service: MacService, disconnected: Boolean) {
        val key = service.disconnectKey
        val current = repository.disconnectedMacIDs
        val next = if (disconnected) current + key else current - key
        if (next == current) return
        repository.disconnectedMacIDs = next
        _uiState.update { it.copy(disconnectedMacIDs = next) }
    }

    /**
     * Closes every connection to [service]. When it was the target, falls back to another computer
     * that is still connected, so sending keeps working.
     */
    private fun dropConnections(service: MacService, wasSelected: Boolean) {
        val live = repository.connectedServices.value
        live.filter { it.matchesReceiver(service) }.forEach(repository::closeConnection)
        val stillConnected = live.filterNot { it.matchesReceiver(service) }
        lastConnectedIDs = stillConnected.map { it.id }.toSet()
        val next = firstInOrder(stillConnected)
        if (wasSelected) {
            connectedMac = next
            autoSelectedServiceID = null
        }
        _uiState.update {
            if (!wasSelected) {
                it.copy(trustedMacs = repository.trustedMacs, connectedMacs = stillConnected)
            } else {
                it.copy(
                    trustedMacs = repository.trustedMacs,
                    connectedMacs = stillConnected,
                    selectedMac = next ?: it.selectedMac,
                    connectionStatus = if (next != null) AndroidConnectionStatus.Connected else AndroidConnectionStatus.Idle,
                    headerStatusText = next?.name ?: it.headerStatusText,
                )
            }.withDerivedValues(repository)
        }
    }

    /**
     * Connects every paired computer listed nearby that is not connected, as iOS keeps a session to
     * each paired receiver. The target's own connect and repair flow is left alone.
     */
    private fun connectOtherPairedMacs(except: String? = null) {
        if (!appInForeground) return
        val state = _uiState.value
        val connectedIDs = repository.connectedServices.value.map { it.id }.toSet()
        val targets = state.services.filter { service ->
            service.id != except &&
                service.id !in connectedIDs &&
                service.id !in backgroundDials &&
                service.id !in backgroundAttemptedIDs &&
                repository.isPaired(service) &&
                !isUserDisconnected(service) &&
                !(service.id == state.selectedMac?.id && (state.isBusy || repairInProgress))
        }
        targets.forEach { service ->
            scope.launch { dialInBackground(service) }
        }
    }

    /** One background connect to a paired computer; null when it threw. */
    private suspend fun dialInBackground(service: MacService): AndroidConnectResult? {
        backgroundDials += service.id
        backgroundAttemptedIDs = backgroundAttemptedIDs + service.id
        _uiState.update { it.copy(backgroundConnectingIDs = backgroundDials.toSet()) }
        val result = try {
            repository.connect(service)
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            null
        } finally {
            backgroundDials -= service.id
            _uiState.update { it.copy(backgroundConnectingIDs = backgroundDials.toSet()) }
        }
        recordDiagnostic("connection.background", "target=${service.name} result=${result?.javaClass?.simpleName ?: "error"}")
        if (result is AndroidConnectResult.Rejected && result.pairingRemoved) {
            _uiState.update { it.copy(trustedMacs = repository.trustedMacs).withDerivedValues(repository) }
        }
        // Disconnected while connecting: close what just opened.
        if (isUserDisconnected(service)) {
            repository.connectedServices.value.filter { it.matchesReceiver(service) }.forEach(repository::closeConnection)
        }
        return result
    }

    /**
     * Dials a paired computer that dropped again and again on the shared backoff until it connects,
     * the person disconnects it, it answers with a refusal, or [reconnectWindowMillis] runs out.
     * The selected computer is skipped while its own repair or a send is running. A computer that
     * is not listed is dialed as soon as discovery lists it again (servicesJob).
     */
    private fun redialAfterDrop(id: String) {
        if (redialJobs[id]?.isActive == true) return
        val deadline = System.nanoTime() + reconnectWindowMillis * 1_000_000
        redialJobs[id] = scope.launch {
            var round = 0
            while (System.nanoTime() < deadline) {
                delay(backoffMillis(round++))
                if (!appInForeground || repository.connectedServices.value.any { it.id == id }) break
                val state = _uiState.value
                val service = state.services.firstOrNull { it.id == id }
                if (service != null && (!repository.isPaired(service) || isUserDisconnected(service))) break
                if (service == null || id in backgroundDials ||
                    (id == state.selectedMac?.id && (state.isBusy || repairInProgress))
                ) {
                    continue
                }
                val result = dialInBackground(service)
                if (result is AndroidConnectResult.Rejected || result is AndroidConnectResult.PairingUnfinished) break
            }
            redialJobs.remove(id)
        }
    }

    /** The wait before redial number [round] (0-based); the last backoff value repeats. */
    private fun backoffMillis(round: Int): Long =
        reconnectBackoffMillis[round.coerceAtMost(reconnectBackoffMillis.lastIndex)]

    /** Connects to the address typed under advanced connection, even while another computer is selected. */
    fun connectManualAddress() {
        val state = _uiState.value
        if (state.isBusy) return
        val service = manualService(state.manualHost, state.manualPort) ?: return
        scope.launch { connectToService(service) }
    }

    /** Removes a paired computer: closes its connection and deletes its pairing record. */
    fun forgetMac(service: MacService) {
        if (_uiState.value.isBusy) return
        val wasSelected = _uiState.value.selectedMac?.matchesReceiver(service) == true
        repository.forgetTrustedMac(service)
        _uiState.update { it.copy(disconnectedMacIDs = repository.disconnectedMacIDs) }
        dropConnections(service, wasSelected)
        if (wasSelected && connectedMac == null) {
            _uiState.update { it.copy(selectedMac = null).withDerivedValues(repository) }
        }
        recordDiagnostic("pairing.forget", "target=${service.name} macID=${service.macID ?: "unknown"}")
    }

    fun updateManualHost(value: String) {
        if (_uiState.value.isBusy) return
        repository.manualHost = value
        connectedMac = null
        autoSelectedServiceID = null
        _uiState.update {
            it.copy(
                selectedMac = null,
                manualHost = repository.manualHost,
                connectionStatus = AndroidConnectionStatus.Idle,
                headerStatusText = "手动输入的设备",
            ).withDerivedValues(repository)
        }
    }

    fun updateManualPort(value: String) {
        if (_uiState.value.isBusy) return
        repository.manualPort = value
        connectedMac = null
        autoSelectedServiceID = null
        _uiState.update {
            it.copy(
                selectedMac = null,
                manualPort = repository.manualPort,
                connectionStatus = AndroidConnectionStatus.Idle,
                headerStatusText = "手动输入的设备",
            ).withDerivedValues(repository)
        }
    }

    /**
     * Saves the custom name; blank goes back to the system name. Paired computers learn the name
     * when a connection is set up, so live connections are closed and reconnect quietly (the same
     * repair as a dropped connection; pairing stays). Like iOS, not while a send is running.
     */
    fun updateSenderDisplayName(value: String) {
        if (_uiState.value.isBusy) return
        val before = repository.senderDisplayName.ifBlank { repository.deviceName }
        repository.senderDisplayName = value.trim()
        _uiState.update { it.copy(senderDisplayName = repository.senderDisplayName).withDerivedValues(repository) }
        val after = repository.senderDisplayName.ifBlank { repository.deviceName }
        if (after == before) return
        val live = repository.connectedServices.value
        recordDiagnostic("settings.senderName.updated", "Updated sender display name; reconnecting ${live.size} computer(s).")
        live.forEach(repository::closeConnection)
    }

    fun updateLaunchesIntoInputMode(value: Boolean) {
        repository.launchesIntoInputMode = value
        _uiState.update { it.copy(launchesIntoInputMode = value).withDerivedValues(repository) }
        recordDiagnostic("settings.launchesIntoInputMode.updated", "launchesIntoInputMode=$value")
    }

    fun updateAppearance(value: AppAppearance) {
        repository.appearance = value
        _uiState.update { it.copy(appearance = value) }
        recordDiagnostic("settings.appearance.updated", "appearance=${value.storageValue}")
    }

    fun updateTargetWhileTyping(value: TargetWhileTyping) {
        repository.targetWhileTyping = value
        _uiState.update { it.copy(targetWhileTyping = value) }
        recordDiagnostic("settings.targetWhileTyping.updated", "targetWhileTyping=${value.storageValue}")
    }

    fun updateInputSensingEnabled(value: Boolean) {
        repository.inputSensingEnabled = value
        _uiState.update { it.copy(inputSensingEnabled = value) }
        updateFocusWatch()
        recordDiagnostic("settings.inputSensing.updated", "inputSensingEnabled=$value")
    }

    /** Receivers read their focus only while a phone in front wants it. */
    private fun updateFocusWatch() {
        repository.setWatchesFocus(_uiState.value.inputSensingEnabled && appInForeground)
    }

    fun updateShowsHideKeyboardButton(value: Boolean) {
        repository.showsHideKeyboardButton = value
        _uiState.update { it.copy(showsHideKeyboardButton = value) }
        recordDiagnostic("settings.showsHideKeyboardButton.updated", "showsHideKeyboardButton=$value")
    }

    fun updateLongPressSendsReturn(value: Boolean) {
        repository.longPressSendsReturn = value
        _uiState.update { it.copy(longPressSendsReturn = value).withDerivedValues(repository) }
        recordDiagnostic("settings.longPressSendsReturn.updated", "longPressSendsReturn=$value")
    }

    fun updateSendWithReturnGesture(value: SendWithReturnGesture) {
        repository.sendWithReturnGesture = value
        _uiState.update { it.copy(sendWithReturnGesture = value).withDerivedValues(repository) }
        recordDiagnostic("settings.sendWithReturnGesture.updated", "sendWithReturnGesture=${value.storageValue}")
    }

    fun updateShowsKeepScreenOnToggle(value: Boolean) {
        repository.showsKeepScreenOnToggle = value
        _uiState.update { it.copy(showsKeepScreenOnToggle = value).withDerivedValues(repository) }
        recordDiagnostic("settings.showsKeepScreenOnToggle.updated", "showsKeepScreenOnToggle=$value")
    }

    fun updateKeepsScreenOn(value: Boolean) {
        repository.keepsScreenOn = value
        _uiState.update { it.copy(keepsScreenOn = value).withDerivedValues(repository) }
        recordDiagnostic("settings.keepsScreenOn.updated", "keepsScreenOn=$value")
    }

    fun updateText(value: String) {
        val oldValue = _uiState.value.text
        textHistory.recordChange(from = oldValue, to = value)
        _uiState.update {
            it.copy(text = value, sendState = AndroidSendState.Idle).withDerivedValues(repository)
        }
    }

    /**
     * Writes the editor text now: on leaving the editor, being interrupted, going to the
     * background and closing. Unchanged text is not written again.
     */
    fun saveEditorTextNow() {
        editorAutosaveJob?.cancel()
        editorAutosaveJob = null
        editorAutosaveSchedule.didSave()
        val store = editorAutosaveStore ?: return
        runCatching { store.save(_uiState.value.text) }.onFailure {
            recordDiagnostic("editor.autosaveFailed", "Could not save editor text: ${it.message}")
        }
    }

    private fun scheduleEditorTextSave(text: String) {
        val now = nowMillis()
        val delayMillis = editorAutosaveSchedule.saveDeadline(afterChangeTo = text, nowMillis = now) - now
        editorAutosaveJob?.cancel()
        if (delayMillis <= 0) {
            saveEditorTextNow()
            return
        }
        editorAutosaveJob = scope.launch {
            delay(delayMillis)
            saveEditorTextNow()
        }
    }

    fun clearText(): Job = scope.launch {
        val current = _uiState.value.text
        if (current.isBlank()) {
            return@launch
        }
        textHistory.recordChange(from = current, to = "")
        _uiState.update { it.copy(text = "", sendState = AndroidSendState.Idle).withDerivedValues(repository) }
        recordDiagnostic("editor.clear", "Cleared editor text.")
    }

    fun undoTextChange() {
        val previous = textHistory.undo(current = _uiState.value.text) ?: return
        _uiState.update { it.copy(text = previous, sendState = AndroidSendState.Idle).withDerivedValues(repository) }
    }

    fun redoTextChange() {
        val next = textHistory.redo(current = _uiState.value.text) ?: return
        _uiState.update { it.copy(text = next, sendState = AndroidSendState.Idle).withDerivedValues(repository) }
    }

    fun copyText() {
        if (_uiState.value.text.isBlank()) {
            return
        }
        recordDiagnostic("editor.copy", "Copied editor text.")
        noticeCopied()
    }

    fun noticeCopied() {
        notify(AndroidOperationNotice(CarrierCopy.Sender.noticeCopied))
    }

    /**
     * The header's retry button. It reconnects to a paired computer, and otherwise searches again:
     * pairing only starts when the person picks a computer and taps pair in the connection dialog.
     */
    fun retryFromHeader() {
        val service = _uiState.value.selectedMac
        if (_uiState.value.canConnect && service != null && repository.isPaired(service)) {
            connect()
        } else {
            refreshDiscovery()
        }
    }

    fun connect(): Job = scope.launch {
        val service = effectiveService() ?: return@launch
        if (!_uiState.value.canConnect) {
            return@launch
        }
        connectToService(service)
    }

    private suspend fun connectToService(service: MacService) {
        userDisconnected = false
        _uiState.update {
            it.copy(
                isBusy = true,
                connectionStatus = AndroidConnectionStatus.Connecting,
                headerStatusText = connectingStatusText(service),
                connectionFailureMessage = null,
                connectionFailureKind = null,
                selectedMac = service,
            ).withDerivedValues(repository)
        }

        val paired = repository.isPaired(service)
        recordDiagnostic(
            "connection.attempt",
            "target=${service.name} host=${service.host} port=${service.port} macID=${service.macID ?: "unknown"} auth=${if (paired) "pairedKey" else "pairing"} discovered=${_uiState.value.services.size}",
        )

        applyEstablishOutcome(establish(service), clearsBusy = true)
    }

    /** Shows the result of connecting: connected, or disconnected with a message. */
    private fun applyEstablishOutcome(outcome: EstablishOutcome, clearsBusy: Boolean) {
        when (outcome) {
            is EstablishOutcome.Connected -> {
                val connectedService = outcome.service
                connectedMac = connectedService
                autoSelectedServiceID = null
                _uiState.update {
                    it.copy(
                        isBusy = if (clearsBusy) false else it.isBusy,
                        connectionStatus = AndroidConnectionStatus.Connected,
                        headerStatusText = connectedService.name,
                        // A quiet repair leaves an earlier message (such as a failed send) in place.
                        connectionFailureMessage = if (clearsBusy) null else it.connectionFailureMessage,
                        connectionFailureKind = null,
                        selectedMac = connectedService,
                        trustedMacs = repository.trustedMacs,
                    ).withDerivedValues(repository)
                }
                rememberInOrder(repository.connectedServices.value)
                adoptFirstInOrder()
            }
            is EstablishOutcome.Failed -> {
                // Like iOS: when the target cannot be reached, another computer that is still
                // connected takes over, so sending keeps working. Not when the target refused
                // (its reason must stay on screen), nor during a send, which must fail rather
                // than go to a computer the person did not choose.
                val failedID = _uiState.value.selectedMac?.id
                val survivor = firstInOrder(repository.connectedServices.value.filterNot { it.id == failedID })?.takeIf {
                    outcome.kind != AndroidConnectionFailureKind.Refused && (clearsBusy || !_uiState.value.isBusy)
                }
                if (survivor != null) {
                    connectedMac = survivor
                    autoSelectedServiceID = null
                    recordDiagnostic("connection.fallback", "Target unreachable; ${survivor.name} is still connected and becomes the target.")
                    _uiState.update {
                        it.copy(
                            isBusy = if (clearsBusy) false else it.isBusy,
                            connectionStatus = AndroidConnectionStatus.Connected,
                            headerStatusText = survivor.name,
                            connectionFailureMessage = null,
                            connectionFailureKind = null,
                            selectedMac = survivor,
                            trustedMacs = repository.trustedMacs,
                        ).withDerivedValues(repository)
                    }
                    return
                }
                connectedMac = null
                _uiState.update {
                    it.copy(
                        isBusy = if (clearsBusy) false else it.isBusy,
                        connectionStatus = AndroidConnectionStatus.Idle,
                        headerStatusText = connectionFailureTitle(outcome.kind),
                        connectionFailureMessage = outcome.message,
                        connectionFailureKind = outcome.kind,
                        trustedMacs = repository.trustedMacs,
                    ).withDerivedValues(repository)
                }
            }
        }
    }

    /**
     * Reconnects [service] without the person noticing when it is quick. The header keeps showing
     * the receiver as connected; after [silentReconnectGraceMillis] it shows "reconnecting", and
     * only a failed reconnect shows it as disconnected. Joins a repair already running.
     */
    private fun repairSilently(service: MacService, reason: String): Job {
        repairJob?.takeIf { it.isActive }?.let { return it }
        repairInProgress = true
        recordDiagnostic("connection.silentRepair", "target=${service.name} host=${service.host} port=${service.port} reason=$reason")
        val job = scope.launch {
            val shownAfterGrace = scope.launch {
                delay(silentReconnectGraceMillis)
                repairShown = true
                showRepairProgress(service)
                recordDiagnostic("connection.silentRepairShown", "Still reconnecting after $silentReconnectGraceMillis ms.")
            }
            val outcome = try {
                establish(service)
            } finally {
                shownAfterGrace.cancel()
                repairInProgress = false
                repairShown = false
            }
            applyEstablishOutcome(outcome, clearsBusy = false)
        }
        repairJob = job
        return job
    }

    /**
     * Shows a repair that is taking a while: "reconnecting to X" only while X can be seen on the
     * network; otherwise the phone is looking for it, which is all it can honestly claim.
     */
    private fun showRepairProgress(service: MacService) {
        if (!repairInProgress || !repairShown) return
        val visible = repository.services.value.any { it.id == service.id }
        _uiState.update {
            it.copy(
                connectionStatus = AndroidConnectionStatus.Connecting,
                headerStatusText = if (visible) CarrierCopy.Sender.connectReconnecting(service.name) else CarrierCopy.Sender.searchSearching,
            ).withDerivedValues(repository)
        }
    }

    /** On return to the foreground, repairs a connection that has been silent too long to trust. */
    private fun repairIfStale(service: MacService?) {
        if (service == null || !repository.isPaired(service)) return
        val lastHeard = repository.lastHeardFrom(service)
        val silentFor = lastHeard?.let { System.currentTimeMillis() - it }
        if (!repairOnResume && silentFor != null && silentFor <= STALE_CONNECTION_MILLIS) return
        repairOnResume = false
        repairSilently(service, if (silentFor == null) "goneAfterResume" else "silentFor=${silentFor}ms")
    }

    /** Makes sure [target] has a live connection, repairing it quietly; throws with copy if it cannot. */
    private suspend fun ensureConnected(target: MacService) {
        repairSilently(target, "send").join()
        if (repository.connectedServices.value.none { it.id == target.id }) {
            throw CarrierUserFacingException(
                _uiState.value.connectionFailureMessage ?: connectionFailureMessage(target),
            )
        }
    }

    /**
     * Sends on the live connection without touching the shown status. Reconnects first only when
     * there is no live connection, and sends again once when the connection turned out to be
     * closed before anything was written (so the receiver cannot paste it twice).
     */
    private suspend fun sendOnLiveConnection(
        target: MacService,
        text: String,
        senderDisplayName: String,
        postPasteAction: CarrierPostPasteAction?,
    ): CarrierDeliveryReceipt? {
        repairJob?.takeIf { it.isActive }?.join()
        if (repository.connectedServices.value.none { it.id == target.id }) {
            ensureConnected(target)
        }
        val liveTarget = connectedMac ?: target
        return try {
            repository.sendText(liveTarget, text, senderDisplayName, postPasteAction)
        } catch (closed: CarrierConnectionClosedException) {
            recordDiagnostic("send.connectionClosed", "Connection closed before writing; reconnecting and sending again.")
            ensureConnected(liveTarget)
            repository.sendText(connectedMac ?: liveTarget, text, senderDisplayName, postPasteAction)
        }
    }

    private sealed interface EstablishOutcome {
        data class Connected(val service: MacService) : EstablishOutcome
        /** [message] is written for the person; the raw cause is already in diagnostics. */
        data class Failed(val message: String, val kind: AndroidConnectionFailureKind) : EstablishOutcome
    }

    /**
     * Connects to [service] the way the iPhone does:
     * 1. try the last known address, briefly when the receiver is paired;
     * 2. if the network fails, restart discovery: Android resolves a service only when it is first
     *    found, so after waking the receiver may listen on a new port that discovery does not
     *    report until it restarts (iOS resolves at dial time and needs no restart);
     * 3. dial again after each shared backoff pause, at the address discovery lists now. A fresh
     *    resolution ends the pause early. Off the LAN, an unlisted receiver is not dialed at all;
     * 4. give up and show an error once [reconnectWindowMillis] has passed since the first attempt.
     * A receiver that answers and closes the session (rejected, not paired, …) is not retried.
     */
    private suspend fun establish(service: MacService): EstablishOutcome {
        var target = service
        var attempt = 1
        /** Whether discovery listed the receiver after it restarted; null before the restart. */
        var rediscovered: Boolean? = null
        val deadline = System.nanoTime() + reconnectWindowMillis * 1_000_000
        while (true) {
            val connectTimeout = if (attempt == 1 && repository.isPaired(target)) {
                CACHED_ADDRESS_CONNECT_TIMEOUT_MILLIS
            } else {
                AndroidV2CarrierClient.CONNECT_TIMEOUT_MS
            }
            val result = try {
                repository.connect(service = target, connectTimeoutMillis = connectTimeout)
            } catch (cancellation: CancellationException) {
                throw cancellation
            } catch (error: CarrierUserFacingException) {
                recordDiagnostic("connection.failed", error.message.orEmpty())
                return EstablishOutcome.Failed(
                    error.message ?: CarrierCopy.Sender.connectUnreachable(target.name),
                    AndroidConnectionFailureKind.Refused,
                )
            } catch (error: Exception) {
                AndroidConnectResult.Unreachable(error.localizedMessage ?: error.javaClass.simpleName)
            }
            when (result) {
                AndroidConnectResult.Connected -> {
                    val connectedService = repository.connectedServices.value.firstOrNull {
                        it.host == target.host && it.port == target.port &&
                            it.appBundleID == target.appBundleID && it.appVariant == target.appVariant
                    } ?: target
                    recordDiagnostic("connection.accepted", "Connected to ${connectedService.name} on attempt $attempt.")
                    return EstablishOutcome.Connected(connectedService)
                }
                is AndroidConnectResult.Rejected -> {
                    repository.closeConnection(target)
                    recordDiagnostic("connection.rejected", "reason=${result.reason} pairingRemoved=${result.pairingRemoved}")
                    return EstablishOutcome.Failed(rejectionMessage(result, target), AndroidConnectionFailureKind.Refused)
                }
                is AndroidConnectResult.PairingUnfinished -> {
                    repository.closeConnection(target)
                    recordDiagnostic("pairing.unfinished", result.detail)
                    return EstablishOutcome.Failed(CarrierCopy.Sender.pairingUnfinished, AndroidConnectionFailureKind.Refused)
                }
                is AndroidConnectResult.Unreachable -> {
                    repository.closeConnection(target)
                    recordDiagnostic(
                        "connection.failed",
                        "attempt=$attempt host=${target.host} port=${target.port} timeoutMs=$connectTimeout ${result.detail}",
                    )
                    if (target.isManualMac()) {
                        return EstablishOutcome.Failed(connectionFailureMessage(target), AndroidConnectionFailureKind.Unreachable)
                    }
                    if (rediscovered == null) {
                        repository.refreshDiscovery()
                        rediscovered = false
                        recordDiagnostic("connection.rediscover", "Re-resolving ${target.name} after a network failure.")
                    }
                    val failed = target
                    val next = if (System.nanoTime() < deadline) nextRetryTarget(failed, attempt, deadline) else null
                    if (repository.services.value.any { it.id == failed.id }) rediscovered = true
                    if (next == null) {
                        // Not found again, or no Wi-Fi/wired network at all: a LAN problem, not the
                        // receiver's. (A phone sharing its hotspot has neither but is still a LAN,
                        // so connecting is always tried; the network only shapes the message.)
                        recordDiagnostic("connection.gaveUp", "${failed.name}: nothing connected within $reconnectWindowMillis ms.")
                        val lostFromNetwork = rediscovered == false || !hasLocalNetwork()
                        return if (lostFromNetwork) {
                            EstablishOutcome.Failed(CarrierCopy.Sender.connectNotFound(failed.name), AndroidConnectionFailureKind.NotFound)
                        } else {
                            EstablishOutcome.Failed(connectionFailureMessage(failed), AndroidConnectionFailureKind.Unreachable)
                        }
                    }
                    target = next
                    showRepairProgress(target)
                    attempt += 1
                    _uiState.update { it.copy(selectedMac = target).withDerivedValues(repository) }
                    recordDiagnostic("connection.retry", "attempt=$attempt host=${target.host} port=${target.port}")
                }
            }
        }
    }

    /**
     * Waits the backoff pause before redial number [attempt] (ended early by a fresh resolution of
     * [failed]) and returns the address to dial: the one discovery lists now, else the last one.
     * Returns null when the window ran out, or the phone is off the LAN and the receiver unlisted
     * until then: dialing the old address would only wait out timeouts (possibly over mobile data).
     */
    private suspend fun nextRetryTarget(failed: MacService, attempt: Int, deadline: Long): MacService? {
        fun remainingMillis() = (deadline - System.nanoTime()) / 1_000_000
        val pause = backoffMillis(attempt - 1).coerceAtMost(remainingMillis()).coerceAtLeast(0)
        withTimeoutOrNull(pause) {
            repository.services.first { services -> services.any { it.id == failed.id && it != failed } }
        }
        repository.services.value.firstOrNull { it.id == failed.id }?.let { return it }
        if (hasLocalNetwork()) return failed
        val listed = withTimeoutOrNull(remainingMillis().coerceAtLeast(0)) {
            repository.services.first { services -> services.any { it.id == failed.id } }
                .first { it.id == failed.id }
        }
        if (listed == null) {
            recordDiagnostic("connection.notFound", "${failed.name} not found and no Wi-Fi or wired LAN; giving up.")
        }
        return listed
    }

    private fun hasLocalNetwork(): Boolean =
        repository.discoveryPrecondition.value == AndroidDiscoveryPrecondition.Available


    /** Sends the editor text; with [pressesReturn] the Mac presses Return after pasting. */
    /** The person picked [service] in the send confirmation: it becomes the target and the send goes on. */
    fun confirmSend(service: MacService): Job? {
        val request = _uiState.value.targetConfirmation ?: return null
        _uiState.update { it.copy(targetConfirmation = null) }
        if (_uiState.value.connectedMacs.none { it.id == service.id }) {
            noticeNotConnected()
            return null
        }
        selectMac(service)
        return send(request.pressesReturn, targetConfirmed = true)
    }

    fun dismissTargetConfirmation() {
        _uiState.update { it.copy(targetConfirmation = null) }
    }

    fun send(pressesReturn: Boolean = false, targetConfirmed: Boolean = false): Job = scope.launch {
        val state = _uiState.value
        // Same order as iOS: empty, then too long, then the rest.
        if (!state.canSend) {
            when {
                !CarrierPayloadPolicy.hasContent(state.text) -> failSend(CarrierCopy.Sender.sendEmpty)
                !CarrierPayloadPolicy.isWithinLengthLimit(state.text) -> failSend(CarrierCopy.Sender.sendTooLong)
                state.connectionStatus != AndroidConnectionStatus.Connected -> noticeNotConnected()
                // Otherwise a send is already running.
            }
            return@launch
        }

        val liveTarget = (state.selectedMac ?: connectedMac)?.takeIf { target -> state.connectedMacs.any { it.id == target.id } }
        recordDiagnostic(
            "send.targetCheck",
            "target=${liveTarget?.name} selected=${state.selectedMac?.id} connectedMac=${connectedMac?.id} " +
                "connected=${state.connectedMacs.joinToString { "${it.name}:${it.id}" }} confirmed=$targetConfirmed",
        )
        if (liveTarget != null) {
            val receiverIDs = state.connectedMacs.map { it.id }
            // Not surely the receiver they mean, or one that surely cannot take the text: the person decides first.
            val wontLandReason = state.wontLandReason
            val reasonToAsk = sendTargetConfirmation.reasonToAsk(receiverIDs, liveTarget.id, nowMillis())
            if (!targetConfirmed && (wontLandReason != null || reasonToAsk != null)) {
                recordDiagnostic("send.targetConfirmationShown", "target=${liveTarget.name} reason=$reasonToAsk wontLand=$wontLandReason")
                _uiState.update { it.copy(targetConfirmation = AndroidTargetConfirmation(pressesReturn)) }
                return@launch
            }
            sendTargetConfirmation.confirm(liveTarget.id, receiverIDs, nowMillis())
        }

        val textToSend = state.text
        val payloadID = UUID.randomUUID().toString().uppercase()
        val frontApp = state.deliveryTarget?.takeIf { it.deliveredAppName != null }
        val now = Instant.now().toString()
        val record = AndroidCarrierRecord(
            id = UUID.randomUUID().toString(),
            payloadID = payloadID,
            kind = AndroidRecordKind.Outgoing,
            status = AndroidRecordStatus.Queued,
            text = textToSend,
            createdAt = now,
            updatedAt = now,
            detail = CarrierCopy.Sender.deliveryQueued,
            targetDeviceName = liveTarget?.name,
            targetAppName = frontApp?.appName,
            targetBundleIdentifier = frontApp?.bundleIdentifier,
        )

        recordStore.upsert(record)
        syncRecords()
        pendingSendClearsEditor = true
        _uiState.update { it.copy(isBusy = true, sendState = AndroidSendState.Sending).withDerivedValues(repository) }

        val target = state.selectedMac ?: connectedMac
        runCatching {
            sendOnLiveConnection(
                target = target ?: throw CarrierUserFacingException(CarrierCopy.Sender.sendTargetRequired),
                text = textToSend,
                senderDisplayName = state.senderDisplayName.ifBlank { state.deviceName },
                postPasteAction = if (pressesReturn) {
                    CarrierPostPasteAction.PressReturn
                } else {
                    null
                },
            )
        }.onSuccess { receipt ->
            receipt?.detail?.let { recordDiagnostic("send.receiptDetail", it) }
            val detail = if (receipt == null) CarrierCopy.Sender.deliverySent else CarrierCopy.Sender.deliveryReceived
            updateRecord(
                record.copy(
                    status = statusForReceipt(receipt),
                    detail = detail,
                    updatedAt = Instant.now().toString(),
                ),
            )
            val clearsEditor = pendingSendClearsEditor &&
                (receipt == null || EditorTextReplacementPolicy.shouldClearEditorAfterDeliveryReceipt(receipt.pasteStatus))
            if (clearsEditor) editorOrigin = null
            if (pendingSendClearsEditor) textHistory.reset()
            _uiState.update {
                it.copy(
                    text = if (clearsEditor) "" else it.text,
                    isBusy = false,
                    sendState = AndroidSendState.Idle,
                    connectionFailureMessage = null,
                ).withDerivedValues(repository)
            }
            notify(
                when {
                    receipt == null -> AndroidOperationNotice(CarrierCopy.Sender.deliverySent)
                    target == null -> AndroidOperationNotice(CarrierCopy.Sender.deliveryReceived)
                    // The app in front now, not when the send began: the receiver pastes right
                    // after its receipt, and reports app changes on the same connection.
                    else -> AndroidOperationNotice(
                        CarrierCopy.Sender.noticeDelivered(target.name),
                        highlight = target.name,
                        app = repository.receiverTargets.value[target.id]?.deliveredAppName,
                    )
                },
            )
            recordDiagnostic("send.succeeded", detail)
        }.onFailure { error ->
            val message = when (error) {
                is CarrierUserFacingException -> error.message ?: CarrierCopy.Sender.sendFailed
                is TimeoutCancellationException -> CarrierCopy.Sender.sendNoReceipt
                else -> CarrierCopy.Sender.sendFailed
            }
            recordDiagnostic("send.error", "${error.javaClass.simpleName}: ${error.localizedMessage}")
            updateRecord(
                record.copy(
                    status = AndroidRecordStatus.Failed,
                    detail = message,
                    updatedAt = Instant.now().toString(),
                ),
            )
            // The connection status is not the send result: it stays as it is unless the
            // connection itself is suspect, which is then repaired quietly like any drop.
            _uiState.update {
                it.copy(
                    isBusy = false,
                    sendState = AndroidSendState.Failed(message),
                    connectionFailureMessage = message,
                    sendFailureMessage = message,
                ).withDerivedValues(repository)
            }
            recordDiagnostic("send.failed", message)
            val connectionSuspect = error !is CarrierUserFacingException
            if (connectionSuspect && target != null) {
                repository.closeConnection(target)
            }
        }
        adoptFirstInOrder()
    }

    fun saveDraft(): Job = scope.launch {
        val state = _uiState.value
        if (!CarrierPayloadPolicy.hasContent(state.text)) {
            failSend(CarrierCopy.Sender.sendEmpty)
            return@launch
        }

        if (state.draftCount >= maximumDraftCount) {
            _uiState.update { it.copy(showsDraftsFull = true) }
            return@launch
        }

        recordStore.upsert(EditorRecordLoad.draft(state.text, origin = null))
        editorOrigin = null
        val nextText = if (EditorTextReplacementPolicy.shouldClearEditorAfterDraftSave(succeeded = true)) "" else state.text
        textHistory.reset()
        _uiState.update {
            it.copy(text = nextText, sendState = AndroidSendState.Idle).withDerivedValues(repository)
        }
        notify(AndroidOperationNotice(CarrierCopy.Sender.noticeDraftSaved))
        syncRecords()
        recordDiagnostic("draft.saved", "Saved draft.")
    }

    /**
     * Puts a draft or a sent record into the editor. Returns whether it is there now; otherwise
     * `recordToLoad` waits for the person to choose, or a message says why not.
     */
    fun loadIntoEditor(record: AndroidCarrierRecord): Boolean {
        val state = _uiState.value
        if (EditorRecordLoad.asksFirst(state.text, loading = record.text, isSending = state.sendState == AndroidSendState.Sending)) {
            _uiState.update { it.copy(recordToLoad = AndroidRecordLoad(record, state.text)) }
            return false
        }
        return replaceEditor(record)
    }

    fun cancelLoading() {
        _uiState.update { it.copy(recordToLoad = null) }
    }

    fun dismissDraftsFull() {
        _uiState.update { it.copy(showsDraftsFull = false) }
    }

    /** Saves the editor text as a draft, then loads the record. */
    fun saveDraftAndLoad(record: AndroidCarrierRecord): Boolean {
        cancelLoading()
        if (!replaceEditor(record, keeping = EditorRecordLoad.draft(_uiState.value.text, origin = editorOrigin))) return false
        notify(AndroidOperationNotice(CarrierCopy.Sender.noticeDraftSaved))
        return true
    }

    /** Loads the record and drops the editor text. Undo brings that text back. */
    fun replaceEditorText(record: AndroidCarrierRecord): Boolean {
        cancelLoading()
        return replaceEditor(record, canUndo = true)
    }

    /** Adds the record after the editor text. */
    fun appendToEditor(record: AndroidCarrierRecord): Boolean {
        cancelLoading()
        if (!exchangeDraft(taking = record, keeping = null)) return false
        // An ordinary edit, so it can be undone.
        updateText(EditorRecordLoad.appending(record.text, _uiState.value.text))
        editorOrigin = null
        saveEditorTextNow()
        return true
    }

    private fun replaceEditor(record: AndroidCarrierRecord, keeping: AndroidCarrierRecord? = null, canUndo: Boolean = false): Boolean {
        if (!exchangeDraft(taking = record, keeping = keeping)) return false
        if (canUndo) textHistory.recordChange(from = _uiState.value.text, to = record.text) else textHistory.reset()
        editorOrigin = record
        val isSending = _uiState.value.sendState == AndroidSendState.Sending
        if (isSending) pendingSendClearsEditor = false
        _uiState.update {
            it.copy(text = record.text, sendState = if (isSending) it.sendState else AndroidSendState.Idle).withDerivedValues(repository)
        }
        // The draft is no longer on disk, so its text must be.
        saveEditorTextNow()
        return true
    }

    /** Takes a loaded draft out of the drafts and puts [keeping] in. Changes nothing when it fails. */
    private fun exchangeDraft(taking: AndroidCarrierRecord, keeping: AndroidCarrierRecord?): Boolean {
        val removing = taking.id.takeIf { taking.kind == AndroidRecordKind.Draft }
        val exchanged = runCatching { recordStore.exchangeDraft(removing, keeping, maximumDraftCount) }.getOrElse {
            notify(AndroidOperationNotice(CarrierCopy.Sender.noticeDraftSaveFailed))
            recordDiagnostic("draft.exchangeFailed", "${it.javaClass.simpleName}: ${it.localizedMessage}")
            return false
        }
        if (exchanged) syncRecords() else _uiState.update { it.copy(showsDraftsFull = true) }
        return exchanged
    }

    fun delete(record: AndroidCarrierRecord) {
        recordStore.delete(record.id)
        syncRecords()
    }

    fun deleteAllDrafts() {
        recordStore.deleteAll(AndroidRecordKind.Draft)
        syncRecords()
    }

    fun deleteAllOutgoingHistory() {
        recordStore.deleteAll(AndroidRecordKind.Outgoing)
        syncRecords()
    }

    fun exportDiagnosticsText(): String = diagnosticLogStore.exportText()

    fun exportDiagnosticsFile(directory: File): File = diagnosticLogStore.exportFile(directory)

    fun close() {
        saveEditorTextNow()
        editorTextJob.cancel()
        cancelSearchTimeout()
        backgroundDisconnectJob?.cancel()
        redialJobs.values.forEach { it.cancel() }
        redialJobs.clear()
        servicesJob.cancel()
        pairedReceiversJob.cancel()
        connectionsJob.cancel()
        discoveryErrorJob.cancel()
        discoveryPreconditionJob.cancel()
        pairingPromptJob.cancel()
        repository.close()
    }

    /**
     * Nothing was sent and the capsule already shows there is no connection, so this is only a
     * short notice; the text stays in the editor.
     */
    private fun noticeNotConnected() {
        _uiState.update {
            it.copy(
                sendState = AndroidSendState.Idle,
                connectionFailureMessage = if (it.showsSendFailure) null else it.connectionFailureMessage,
            ).withDerivedValues(repository)
        }
        notify(AndroidOperationNotice(CarrierCopy.Sender.sendNoConnection))
        recordDiagnostic("send.notConnected", CarrierCopy.Sender.sendNoConnection)
    }

    private fun failSend(message: String) {
        _uiState.update {
            it.copy(sendState = AndroidSendState.Failed(message), connectionFailureMessage = message, sendFailureMessage = message).withDerivedValues(repository)
        }
        recordDiagnostic("send.failed", message)
    }

    private fun updateRecord(record: AndroidCarrierRecord) {
        recordStore.upsert(record)
        syncRecords()
    }

    private fun syncRecords() {
        _uiState.update {
            it.copy(
                records = recordStore.records,
                drafts = recordStore.drafts,
                outgoingHistory = recordStore.outgoingHistory,
                draftCount = recordStore.drafts.size,
                diagnostics = diagnosticLogStore.recent(),
                trustedMacs = repository.trustedMacs,
            ).withDerivedValues(repository)
        }
    }

    private fun recordDiagnostic(name: String, message: String) {
        diagnosticLogStore.append(name, message)
        _uiState.update { it.copy(diagnostics = diagnosticLogStore.recent()).withDerivedValues(repository) }
    }

    private fun recordServicesDiagnostic(services: List<MacService>) {
        val signature = services.joinToString("|") {
            "${it.name}@${it.host}:${it.port}:${it.macID.orEmpty()}:${it.appBundleID.orEmpty()}:${it.appVariant.orEmpty()}"
        }
        if (signature == lastServicesDiagnosticSignature) {
            return
        }
        lastServicesDiagnosticSignature = signature
        val message = if (services.isEmpty()) {
            "No Mac services discovered."
        } else {
            services.joinToString { service ->
                buildString {
                    append("${service.name}@${service.host}:${service.port}")
                    service.macID?.takeIf { it.isNotBlank() }?.let { append(" macID=$it") }
                    service.appVariant?.takeIf { it.isNotBlank() }?.let { append(" appVariant=$it") }
                    service.appBundleID?.takeIf { it.isNotBlank() }?.let { append(" appBundleID=$it") }
                }
            }
        }
        recordDiagnostic("discovery.services", message)
    }

    private fun effectiveService(): MacService? =
        _uiState.value.selectedMac ?: manualService(_uiState.value.manualHost, _uiState.value.manualPort)

    private fun autoConnectTarget(
        services: List<MacService>,
        current: AndroidComposerUiState,
        selected: MacService?,
    ): MacService? {
        if (connectedMac != null ||
            current.isBusy ||
            current.connectionStatus == AndroidConnectionStatus.Connecting ||
            current.connectionStatus == AndroidConnectionStatus.Connected ||
            (selected != null && selected.id != autoSelectedServiceID)
        ) {
            return null
        }

        val trustedServices = services.filter { service ->
            service.id !in autoConnectAttemptedServiceIDs && repository.isPaired(service) &&
                !isUserDisconnected(service)
        }
        return trustedServices.singleOrNull()
    }

    private fun autoSelectTarget(
        services: List<MacService>,
        current: AndroidComposerUiState,
    ): MacService? {
        if (connectedMac != null ||
            current.isBusy ||
            current.connectionStatus == AndroidConnectionStatus.Connecting ||
            current.connectionStatus == AndroidConnectionStatus.Connected
        ) {
            return null
        }

        return candidateTargets(services).singleOrNull()
    }

    /**
     * Computers that may become the target on their own: never hidden ones, and on a phone that has
     * paired computers only those, since the others are offered after its own were looked for.
     */
    private fun candidateTargets(services: List<MacService>): List<MacService> =
        repository.nearbyReceivers.visible(services) { it.disconnectKey }
            .filter { repository.trustedMacs.isEmpty() || repository.isPaired(it) }

    private fun connectingStatusText(service: MacService): String {
        if (service.isManualMac()) {
            return "正在连接到手动输入的设备"
        }
        return "正在连接到 ${service.name}"
    }

    /** What the person sees when a connection fails; the raw network error goes to diagnostics only. */
    private fun connectionFailureMessage(service: MacService): String =
        if (service.isManualMac()) {
            CarrierCopy.Sender.connectManualUnreachable
        } else {
            CarrierCopy.Sender.connectUnreachable(service.name)
        }

    /** What the person sees when the receiver closes the session; the reason goes to diagnostics. */
    private fun rejectionMessage(result: AndroidConnectResult.Rejected, service: MacService): String {
        if (result.pairingRemoved) return CarrierCopy.Sender.pairingInvalid(service.name)
        return when (result.reason) {
            CoreCloseReason.PAIRING_REJECTED -> CarrierCopy.Sender.pairingRejected(service.name)
            CoreCloseReason.PAIRING_NOT_OPEN -> CarrierCopy.Sender.pairingBusy(service.name)
            CoreCloseReason.UNSUPPORTED_VERSION -> CarrierCopy.Sender.pairingVersionIncompatible
            // Not yet paired: the receiver declined or the key exchange failed, so pairing did not finish.
            CoreCloseReason.NOT_PAIRED, CoreCloseReason.HANDSHAKE_FAILED -> CarrierCopy.Sender.pairingUnfinished
            CoreCloseReason.REPLACED,
            CoreCloseReason.HEARTBEAT_TIMEOUT,
            CoreCloseReason.PROTOCOL_VIOLATION,
            CoreCloseReason.SHUTDOWN -> connectionFailureMessage(service)
        }
    }

    private val AndroidDiscoveryPrecondition.diagnosticMessage: String
        get() = when (this) {
            AndroidDiscoveryPrecondition.Available -> "Network can support local discovery."
            AndroidDiscoveryPrecondition.NoNetwork -> "No active network; Mac discovery cannot run."
            AndroidDiscoveryPrecondition.NotLocalNetwork -> "Active network is not Wi-Fi or Ethernet; Mac discovery may not reach the LAN."
        }

    private fun MacService.isManualMac(): Boolean = name == "手动输入的设备"

    private fun statusForReceipt(receipt: CarrierDeliveryReceipt?): AndroidRecordStatus {
        return when (receipt?.pasteStatus) {
            CarrierDeliveryReceipt.PasteStatus.Posted -> AndroidRecordStatus.PastePosted
            CarrierDeliveryReceipt.PasteStatus.UnverifiedPosted -> AndroidRecordStatus.PasteUnverified
            CarrierDeliveryReceipt.PasteStatus.Failed -> AndroidRecordStatus.PasteFailed
            CarrierDeliveryReceipt.PasteStatus.Received, null -> AndroidRecordStatus.Received
        }
    }

    private fun AndroidComposerUiState.withDerivedValues(
        repository: AndroidCarrierRepository,
    ): AndroidComposerUiState {
        val service = selectedMac ?: manualService(manualHost, manualPort)
        val canConnect = service != null &&
            !isBusy &&
            connectionStatus != AndroidConnectionStatus.Connected
        val connected = connectionStatus == AndroidConnectionStatus.Connected
        return copy(
            canSend = CarrierPayloadPolicy.canSend(text) && connected && sendState != AndroidSendState.Sending && !isBusy,
            canSaveDraft = CarrierPayloadPolicy.hasContent(text),
            canUndo = textHistory.canUndo,
            canRedo = textHistory.canRedo,
            canConnect = canConnect,
        )
    }

}

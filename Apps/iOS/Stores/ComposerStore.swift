import Combine
import Foundation
import TypeCarrierCore
import UIKit

@MainActor
final class ComposerStore: ObservableObject {
    private static let maximumDraftCount = ComposerRecordStore.maximumDraftCount
    private static let draftLimitMessage = "请先处理或删除一些草稿，再保存新的草稿。"

    enum SendState: Equatable {
        case idle
        case sending
        case failed(String)

        var diagnosticName: String {
            switch self {
            case .idle:
                "idle"
            case .sending:
                "sending"
            case .failed:
                "failed"
            }
        }
    }

    /// A new value per event, so the same text shown twice in a row still shows again.
    struct OperationNotice: Equatable {
        let id = UUID()
        let text: String
        /// The part of `text` to stress (the device a send was delivered to): bold, in the ok
        /// level's soft green. The capsule itself stays plain.
        var highlight: String?
        /// The app the text went to, shown after `text` as its badge and name.
        var app: String?
    }

    enum ConnectionStatus: Equatable {
        case idle
        case searching
        case notFound
        case connecting
        case connected

        var displayText: String {
            switch self {
            case .idle:
                "空闲"
            case .searching:
                "正在搜索"
            case .notFound:
                CarrierV2Client.searchTimedOutMessage
            case .connecting:
                "正在连接"
            case .connected:
                "已连接"
            }
        }
    }

    @Published var text = "" {
        didSet {
            if text != oldValue {
                scheduleEditorTextSave()
            }

            guard shouldRecordTextChange else {
                return
            }

            textHistory.recordChange(from: oldValue, to: text)
        }
    }
    /// The last target each connected receiver reported, by peer ID.
    @Published private var receiverTargets: [String: DeliveryTarget] = [:]

    /// Where a paste would land on the selected receiver right now: its front app and whether the
    /// focus takes text. Nil until the receiver reports one.
    var deliveryTarget: DeliveryTarget? {
        #if DEBUG
        if let debugScenario, debugScenario != .targetMultiDevice { return debugScenario.sampleTarget }
        #endif
        guard let id = selectedTarget?.id else { return nil }
        return receiverTargets[id]
    }
    /// The experimental input sensing (off by default): marks the send button with whether the
    /// focus on the selected receiver takes text, and asks before sending where it surely does not.
    @Published private(set) var inputSensingEnabled = false
    /// Receivers read their focus only while a phone in front wants it.
    private var isInForeground = true

    var sendReadiness: SendReadiness? {
        // Only beside a send that can happen: with nothing to send there is nothing to predict.
        guard inputSensingEnabled, canSend, connectionStatus == .connected, let deliveryTarget else { return nil }
        switch deliveryTarget.state {
        case .editable: return .willLand
        case .unknown: return .unsure
        case .notEditable, .secureField, .locked: return .wontLand
        }
    }

    /// Why a send to the selected receiver would not land, when input sensing knows for sure.
    var wontLandReason: DeliveryTarget.State? {
        guard sendReadiness == .wontLand else { return nil }
        return deliveryTarget?.state
    }

    func setInputSensingEnabled(_ enabled: Bool) {
        userDefaults.set(enabled, forKey: ComposerPreferenceKeys.inputSensing)
        inputSensingEnabled = enabled
        updateFocusWatch()
    }

    private func updateFocusWatch() {
        carrierService.watchesFocus = inputSensingEnabled && isInForeground
    }

    @Published private(set) var sendState: SendState = .idle {
        didSet { sendFailureMessage = nil }
    }
    /// Why the last send did not go through, shown under the header like Android does. Only send
    /// failures with user-facing copy; storage errors stay out of the composer.
    @Published private(set) var sendFailureMessage: String?
    /// A one-line notice for an operation that just succeeded (sent, draft saved), shown above the
    /// footer for a moment. The send button itself only ever reads 发送 or 发送中.
    @Published private(set) var operationNotice: OperationNotice?
    @Published private(set) var records: [CarrierRecord] = []
    @Published private(set) var editorResetGeneration = 0
    @Published private(set) var draftLimitErrorMessage: String?
    @Published private(set) var historyRetention: SendHistoryRetention = .default
    @Published private(set) var historyRetentionErrorMessage: String?
    @Published private(set) var customSenderDisplayName: String

    @Published private(set) var carrierService: CarrierV2Client
    let debugDiagnosticLogFileURL: URL?
    private let recordStore: ComposerRecordStore?
    /// The editor text on disk, restored at launch after the app was killed or crashed.
    private let editorAutosave: EditorAutosaveStore?
    private var editorAutosaveSchedule = EditorAutosaveSchedule()
    private var editorAutosaveTask: Task<Void, Never>?
    private let systemDeviceName: String
    /// The system gave only the model name, not the one the person set.
    let systemDeviceNameIsGeneric: Bool
    private let senderDeviceID: String
    @Published private(set) var targetSelection: ReceiverTargetSelection
    /// A send waiting for the person to confirm which receiver it goes to (see SendTargetConfirmation).
    @Published var targetConfirmationRequest: TargetConfirmationRequest?
    private var sendTargetConfirmation = SendTargetConfirmation()
    private let userDefaults: UserDefaults
    private let receiverOrderStore: ReceiverOrderStore
    private let nearbyPreferences: NearbyReceiverPreferences
    private let displayNamePreference: DeviceNamePreference
    private let deliveryConfirmationWait: DeliveryConfirmationWait
    private var pendingRecordID: UUID?
    /// The receiver the pending send went to, named in the delivered notice.
    private var pendingTargetName: String?
    private var pendingTargetID: String?
    private var pendingSendPreservesActiveInputSession = false
    /// Off once another text took the editor while a send was under way: the receipt must not clear it.
    private var pendingSendClearsEditor = true
    /// The record the editor text was last loaded from. A draft leaves the drafts while it is here.
    private var editorOrigin: CarrierRecord?
    /// The record waiting for the person to say what happens to the text already in the editor.
    @Published private(set) var recordToLoad: RecordLoad?
    private var hasStarted = false
    private let backgroundDisconnectGraceSeconds: TimeInterval
    private var backgroundStopTask: Task<Void, Never>?
    /// Keeps the app running through the background grace so the disconnect at its end happens on
    /// time and the receiver sees it at once. Without it iOS suspends the app within seconds.
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    /// Receivers connected when the app went to the background; any of them gone on return is
    /// reconnected silently, the same as a drop while the app is open.
    private var receiversAtBackground: [CarrierPeer] = []
    private var foregroundRecovery: ForegroundConnectionRecovery
    private var textHistory = TextEditHistory()
    private var shouldRecordTextChange = true
    private var carrierServiceCancellables: Set<AnyCancellable> = []
    private var cancellables: Set<AnyCancellable> = []
    /// A receiver that dropped on its own looks connected for a short grace (same as Android).
    private let reconnectHold = SilentReconnectHold()

    init(
        backgroundDisconnectGraceSeconds: TimeInterval = ForegroundConnectionRecovery.defaultBackgroundDisconnectGraceSeconds,
        deliveryConfirmationTimeout: Duration = CarrierTiming.deliveryReceiptTimeout,
        userDefaults: UserDefaults = .standard,
        systemDeviceName: String = UIDevice.current.name,
        systemDeviceModel: String = UIDevice.current.model
    ) {
        let namePreference = DeviceNamePreference(defaults: userDefaults, key: ComposerPreferenceKeys.senderDisplayName)
        displayNamePreference = namePreference
        let storedCustomSenderDisplayName = namePreference.customName
        self.backgroundDisconnectGraceSeconds = backgroundDisconnectGraceSeconds
        deliveryConfirmationWait = DeliveryConfirmationWait(timeout: deliveryConfirmationTimeout)
        self.userDefaults = userDefaults
        let orderStore = ReceiverOrderStore(defaults: userDefaults)
        receiverOrderStore = orderStore
        nearbyPreferences = NearbyReceiverPreferences(defaults: userDefaults)
        self.systemDeviceName = systemDeviceName
        // Without the user-assigned-device-name entitlement iOS reports only the model ("iPhone").
        systemDeviceNameIsGeneric = systemDeviceName.trimmingCharacters(in: .whitespacesAndNewlines) == systemDeviceModel
        let deviceID = userDefaults.string(forKey: "senderStableDeviceID") ?? UUID().uuidString
        senderDeviceID = deviceID
        userDefaults.set(deviceID, forKey: "senderStableDeviceID")
        targetSelection = ReceiverTargetSelection(order: orderStore.load())
        customSenderDisplayName = storedCustomSenderDisplayName
        foregroundRecovery = ForegroundConnectionRecovery(
            backgroundDisconnectGraceSeconds: backgroundDisconnectGraceSeconds
        )
        debugDiagnosticLogFileURL = try? CarrierDiagnosticLogStore.defaultFileURL(fileName: "ios-debug-events.jsonl")
        editorAutosave = (try? CarrierRecordStore.defaultFileURL(fileName: "ios-editor-text.txt"))
            .map(EditorAutosaveStore.init(fileURL:))
        inputSensingEnabled = userDefaults.bool(forKey: ComposerPreferenceKeys.inputSensing)
        carrierService = Self.makeCarrierService(
            displayName: CarrierDeviceIdentity.preferredDisplayName(
                customName: storedCustomSenderDisplayName,
                systemName: systemDeviceName
            ),
            deviceID: senderDeviceID,
            diagnosticLogFileURL: debugDiagnosticLogFileURL
        )
        do {
            let directory = try CarrierRecordStore.defaultFileURL(fileName: "ios-drafts.json").deletingLastPathComponent()
            recordStore = try ComposerRecordStore(directory: directory)
            records = recordStore?.records ?? []
            historyRetention = recordStore?.retention ?? .default
        } catch {
            recordStore = nil
            records = []
            sendState = .failed("历史记录存储不可用：\(error.localizedDescription)")
        }
        // Whatever was in the editor when the app was killed or crashed. Set in init, so it is
        // neither an undo step nor a change to save again.
        text = editorAutosave?.savedText ?? ""

        bindCarrierService()
        #if DEBUG
        applyDebugScenario()
        #endif

        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleAppDidBecomeActive()
                }
            }
            .store(in: &cancellables)

        // A call, Control Center or the app switcher: the app may be closed from there.
        NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)
            .sink { [weak self] _ in
                // Posted on the main thread; save before returning rather than on a later hop.
                MainActor.assumeIsolated { self?.saveEditorTextNow() }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleAppWillEnterForeground()
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.handleAppDidEnterBackground()
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)
            .sink { [weak self] _ in
                // The process ends right after this returns, so the text is saved here, not in
                // the task below that may never run.
                MainActor.assumeIsolated { self?.saveEditorTextNow() }
                Task { @MainActor [weak self] in
                    self?.handleAppWillTerminate()
                }
            }
            .store(in: &cancellables)
    }

    var connectionState: ConnectionState {
        carrierService.connectionState
    }

    var diagnostics: CarrierDiagnostics {
        carrierService.diagnostics
    }

    var senderDisplayName: String {
        CarrierDeviceIdentity.preferredDisplayName(
            customName: customSenderDisplayName,
            systemName: systemDeviceName
        )
    }

    var systemSenderDisplayName: String {
        CarrierDeviceIdentity.preferredDisplayName(customName: nil, systemName: systemDeviceName)
    }

    /// The system's name is longer than a device name may be, so the system name in use is cut short.
    var systemDeviceNameIsTruncated: Bool {
        CarrierDeviceIdentity.exceedsDisplayNameLimit(systemDeviceName)
    }

    var canSend: Bool {
        CarrierPayload.canSend(text) && selectedTarget != nil && sendState != .sending
    }

    var canRestartConnection: Bool {
        #if DEBUG
        if let debugScenario { return debugScenario.status != .connected }
        #endif
        // Same rule on Android: retry only while not connected and not sending. A receiver held
        // through a silent reconnect still counts as connected.
        guard sendState != .sending, reconnectHold.heldPeers.isEmpty else {
            return false
        }

        return connectionState.isManualRestartEligible
    }

    var connectionStatus: ConnectionStatus {
        #if DEBUG
        if let debugScenario { return debugScenario.status }
        #endif
        if !connectedReceivers.isEmpty || !reconnectHold.heldPeers.isEmpty { return .connected }
        if !connectingReceivers.isEmpty { return .connecting }
        return switch connectionState {
        case .connected:
            .connected
        case .connecting, .reconnecting:
            .connecting
        case .searching:
            .searching
        case .failed where carrierService.searchTimedOut:
            // An unpaired Mac nearby is not "nothing found": the pairing prompt is the next step.
            nearbyUnpairedMacs.isEmpty ? .notFound : .idle
        default:
            .idle
        }
    }

    var connectedReceivers: [CarrierPeer] {
        #if DEBUG
        if debugScenario?.showsConfirmation == true || debugScenario == .targetLongName { return ComposerDebugScenario.sampleReceivers }
        if debugScenario == .targetMultiDevice { return ComposerDebugScenario.multiDeviceReceivers }
        #endif
        return carrierService.connectedPeers.filter { $0.role == .receiver }
    }

    var selectedTarget: CarrierPeer? { targetSelection.target(in: connectedReceivers) }

    var connectingReceivers: [CarrierPeer] {
        carrierService.connectingPeers.filter { $0.role == .receiver }
    }

    var showsTargetPicker: Bool { connectedReceivers.count >= 2 }

    /// The one receiver being reconnected after the grace, if that is all that is going on.
    private var reconnectingReceiver: CarrierPeer? {
        guard connectedReceivers.isEmpty, connectingReceivers.count == 1,
              let peer = connectingReceivers.first, reconnectHold.reconnectingIDs.contains(peer.id) else { return nil }
        return peer
    }

    var headerStatusText: String {
        #if DEBUG
        if debugScenario == .targetMultiDevice, let target = selectedTarget { return target.displayName }
        if let debugScenario { return debugScenario.headerText }
        #endif
        if let target = selectedTarget { return target.displayName }
        if let held = reconnectHold.heldPeers.first, connectedReceivers.isEmpty { return held.displayName }
        if let peer = reconnectingReceiver { return CarrierCopy.Sender.connectReconnecting(device: peer.displayName) }
        if connectingReceivers.count > 1 { return "连接 \(connectingReceivers.count) 台" }
        if let peer = connectingReceivers.first { return peer.displayName }
        if let name = connectionState.peerName { return name }
        if carrierService.searchTimedOut, !nearbyUnpairedMacs.isEmpty { return "未连接" }
        return connectionStatus.displayText
    }

    var headerAccessibilityText: String {
        #if DEBUG
        if let debugScenario { return debugScenario.headerText }
        #endif
        if let target = selectedTarget { return "已连接 \(target.displayName)" }
        if let held = reconnectHold.heldPeers.first, connectedReceivers.isEmpty { return "已连接 \(held.displayName)" }
        if let peer = reconnectingReceiver { return CarrierCopy.Sender.connectReconnecting(device: peer.displayName) }
        if connectingReceivers.count > 1 { return "正在连接 \(connectingReceivers.count) 台设备" }
        if let peer = connectingReceivers.first { return "正在连接 \(peer.displayName)" }
        if let name = connectionState.peerName { return "正在连接 \(name)" }
        return connectionStatus.displayText
    }

    func selectReceiver(_ peer: CarrierPeer) {
        guard connectedReceivers.contains(where: { $0.id == peer.id }) else { return }
        updateTargets(reason: "picked") { $0.select(peer, connected: connectedReceivers) }
        #if DEBUG
        if debugScenario == .targetMultiDevice { return }
        #endif
        sendTargetConfirmation.confirm(targetID: peer.id, receiverIDs: connectedReceivers.map(\.id))
    }

    /// The person picked `peer` in the send confirmation: it becomes the target and the send goes on.
    func confirmSend(to peer: CarrierPeer, request: TargetConfirmationRequest) {
        targetConfirmationRequest = nil
        guard connectedReceivers.contains(where: { $0.id == peer.id }) else {
            noticeNotConnected()
            return
        }
        selectReceiver(peer)
        send(
            preservesActiveInputSession: request.preservesActiveInputSession,
            postPasteAction: request.postPasteAction,
            targetConfirmed: true
        )
    }

    private func reconcileTargets() {
        updateTargets(reason: "reconciled") { $0.reconcile(connected: connectedReceivers) }
    }

    /// Every change of the target goes through here: a changed order is kept, a changed target logged.
    private func updateTargets(reason: String, _ change: (inout ReceiverTargetSelection) -> Void) {
        let previous = targetSelection
        var next = previous
        change(&next)
        guard next != previous else { return }
        targetSelection = next
        #if DEBUG
        // Debug scenarios fake their receivers; they do not belong in the person's order.
        if debugScenario != nil { return }
        #endif
        if next.order != previous.order { receiverOrderStore.save(next.order) }
        if next.selectedID != previous.selectedID {
            carrierService.recordDiagnosticMarker(
                "target.changed",
                message: "reason=\(reason) from=\(previous.selectedID ?? "none") to=\(next.selectedID ?? "none") order=\(next.order.ids.joined(separator: ","))"
            )
        }
    }

    var connectionFailureMessage: String? {
        #if DEBUG
        if let debugScenario { return debugScenario.status == .notFound ? CarrierCopy.Sender.searchTimedOutTitle : nil }
        #endif
        if carrierService.searchTimedOut, !nearbyUnpairedMacs.isEmpty {
            return nil
        }
        if case .failed(let message) = connectionState {
            return message
        }
        return nil
    }

    var connectionRecoverySuggestion: String? {
        #if DEBUG
        if let debugScenario { return debugScenario.status == .notFound ? CarrierCopy.Sender.searchTimedOut : nil }
        #endif
        if carrierService.searchTimedOut {
            return CarrierCopy.Sender.searchTimedOut
        }
        return diagnostics.connectionRecoverySuggestion
    }

    /// Macs seen nearby that this phone has not paired with, kept from the last search, without
    /// those the person chose not to see.
    var nearbyUnpairedMacs: [CarrierV2DiscoveredReceiver] {
        nearbyPreferences.visible(discoveredUnpairedMacs)
    }

    /// The ones the person has not been told about yet, announced with a dot while connected.
    var newNearbyMacs: [CarrierV2DiscoveredReceiver] {
        nearbyPreferences.new(in: discoveredUnpairedMacs)
    }

    private var discoveredUnpairedMacs: [CarrierV2DiscoveredReceiver] {
        #if DEBUG
        if let debugScenario { return debugScenario.nearbyMacs }
        #endif
        return carrierService.availableReceivers
    }

    var hiddenNearbyMacs: [NearbyReceiverPreferences.HiddenReceiver] {
        nearbyPreferences.hidden.filter { hidden in
            !carrierService.pairedReceivers.contains { $0.deviceID == hidden.id }
        }
    }

    var hasPairedReceiver: Bool {
        #if DEBUG
        if let debugScenario { return debugScenario != .notFoundNeverPaired }
        #endif
        return !carrierService.pairedReceivers.isEmpty
    }

    var showsNewReceiverDot: Bool {
        connectionStatus == .connected && !newNearbyMacs.isEmpty
    }

    /// What the home capsule offers instead of a plain status while nothing is connected.
    enum PairingOffer: Equatable {
        /// Computers nearby that can be paired.
        case nearby([CarrierV2DiscoveredReceiver])
        /// Nothing found, and this phone has never paired: the way to the connections page.
        case connectionsPage
    }

    /// Same rule on Android: a phone that has paired computers looks for those first, and offers
    /// others only once that search is over.
    var pairingOffer: PairingOffer? {
        let status = connectionStatus
        guard status != .connected, status != .connecting, !(status == .searching && hasPairedReceiver) else { return nil }
        let nearby = nearbyUnpairedMacs
        if !nearby.isEmpty { return .nearby(nearby) }
        return status == .notFound && !hasPairedReceiver ? .connectionsPage : nil
    }

    /// The person saw these: no more dot for them, but they stay listed.
    func acknowledgeNearbyMacs() {
        if nearbyPreferences.acknowledge(newNearbyMacs.map(\.id)) { objectWillChange.send() }
    }

    func hideNearbyMac(_ receiver: CarrierV2DiscoveredReceiver) {
        nearbyPreferences.hide(receiver)
        objectWillChange.send()
    }

    func unhideNearbyMac(id: String) {
        if nearbyPreferences.unhide(id) { objectWillChange.send() }
    }

    var sendButtonText: String {
        sendState == .sending ? "发送中" : "发送"
    }

    var drafts: [CarrierRecord] {
        records.filter { $0.kind == .draft }
    }

    var draftCount: Int {
        drafts.count
    }

    var outgoingHistory: [CarrierRecord] {
        records.filter { $0.kind == .outgoing }
    }

    var canSaveDraft: Bool {
        CarrierPayload.hasContent(text)
    }

    var textLengthIndicator: CarrierTextLengthIndicator {
        CarrierTextLengthIndicator(text: text)
    }

    var canUndo: Bool {
        textHistory.canUndo
    }

    var canRedo: Bool {
        textHistory.canRedo
    }

    var hasEditorText: Bool {
        !text.isEmpty
    }

    func start() {
        guard !hasStarted else {
            return
        }

        hasStarted = true
        carrierService.start { [weak self] envelope, peer in
            self?.handle(envelope, sourceID: peer.id)
        }
    }

    func restartConnection() {
        cancelBackgroundStop()
        stopCarrierService()
        hasStarted = false
        sendState = .idle
        start()
    }

    func setCustomSenderDisplayName(_ name: String) {
        guard sendState != .sending else { return }
        let normalizedName = displayNamePreference.save(name)
        let oldDisplayName = senderDisplayName
        customSenderDisplayName = normalizedName

        guard senderDisplayName != oldDisplayName else {
            return
        }

        rebuildSenderService(rebuiltReason: "sender.displayName.updated")
    }

    func makeDebugDiagnosticExportURL(now: Date = Date()) throws -> URL {
        guard let debugDiagnosticLogFileURL else {
            throw CarrierDiagnosticExportError.missingLogFile
        }

        carrierService.recordDiagnosticMarker(
            "diagnostic.exportPrepared",
            message: "Prepared timestamped debug diagnostic export."
        )
        return try CarrierDiagnosticExport.createTimestampedCopy(
            sourceURL: debugDiagnosticLogFileURL,
            directory: CarrierDiagnosticExport.defaultExportDirectory(),
            prefix: "ios-debug-events",
            now: now
        )
    }

    private static func makeCarrierService(
        displayName: String,
        deviceID: String,
        diagnosticLogFileURL: URL?
    ) -> CarrierV2Client {
        CarrierV2Client(
            displayName: displayName,
            deviceID: deviceID,
            diagnosticLogFileURL: diagnosticLogFileURL
        )
    }

    private func rebuildSenderService(rebuiltReason: String) {
        let shouldRestart = hasStarted
        stopCarrierService()
        carrierServiceCancellables.removeAll()
        carrierService = Self.makeCarrierService(
            displayName: senderDisplayName,
            deviceID: senderDeviceID,
            diagnosticLogFileURL: debugDiagnosticLogFileURL
        )
        bindCarrierService()
        hasStarted = false

        guard shouldRestart else {
            return
        }

        sendState = .idle
        start()
        carrierService.recordDiagnosticMarker(
            rebuiltReason,
            message: "Created a fresh sender service with displayName=\(senderDisplayName)."
        )
    }

    /// Stops the service on purpose: the drop that follows is not a silent reconnect.
    private func stopCarrierService() {
        reconnectHold.reset()
        carrierService.stop()
    }

    private func bindCarrierService() {
        updateFocusWatch()
        carrierServiceCancellables.removeAll()
        reconnectHold.reset()

        reconnectHold.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &carrierServiceCancellables)

        carrierService.objectWillChange
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &carrierServiceCancellables)

        carrierService.$connectionState
            .sink { [weak self] state in
                Task { @MainActor [weak self] in
                    self?.handleConnectionStateChanged(state)
                }
            }
            .store(in: &carrierServiceCancellables)
        carrierService.$pairedReceivers
            .sink { [weak self] receivers in
                self?.nearbyPreferences.receiversPaired(receivers.map(\.deviceID))
            }
            .store(in: &carrierServiceCancellables)
        carrierService.unpairedReceiverIDs
            .sink { [weak self] deviceID in
                self?.updateTargets(reason: "unpaired") { $0.forget(CarrierV2Client.peerID(forDeviceID: deviceID)) }
            }
            .store(in: &carrierServiceCancellables)
        carrierService.$connectedPeers
            .sink { [weak self] peers in
                // Consume each published snapshot directly so rapid disconnect/reconnect
                // events cannot be collapsed into a later service state.
                guard let self else { return }
                #if DEBUG
                // Debug scenarios fake their receivers; the real (empty) list would clear the pick.
                if self.debugScenario != nil { return }
                #endif
                self.updateTargets(reason: "connections") { $0.reconcile(connected: peers) }
                // A receiver that left takes its target with it; a reconnect reports it again.
                let connectedIDs = Set(peers.map(\.id))
                if self.receiverTargets.keys.contains(where: { !connectedIDs.contains($0) }) {
                    self.receiverTargets = self.receiverTargets.filter { connectedIDs.contains($0.key) }
                }
                let intended = Set(self.carrierService.disconnectedReceiverIDs.map(CarrierV2Client.peerID(forDeviceID:)))
                self.reconnectHold.update(connected: peers.filter { $0.role == .receiver }, intendedDisconnects: intended)
            }
            .store(in: &carrierServiceCancellables)
    }

    func recordEditorDiagnosticMarker(
        _ name: String,
        modelTextLength: Int,
        visibleTextLength: Int,
        visibleTextLengthAfterSync: Int? = nil,
        isFocused: Bool,
        isFirstResponder: Bool,
        source: String
    ) {
        var parts = [
            "source=\(source)",
            "modelLength=\(modelTextLength)",
            "visibleLength=\(visibleTextLength)",
            "focused=\(isFocused)",
            "firstResponder=\(isFirstResponder)",
            "hasEditorText=\(hasEditorText)",
            "canSend=\(canSend)",
            "canSaveDraft=\(canSaveDraft)",
            "sendState=\(sendState.diagnosticName)",
            "editorResetGeneration=\(editorResetGeneration)"
        ]

        if let visibleTextLengthAfterSync {
            parts.append("visibleLengthAfterSync=\(visibleTextLengthAfterSync)")
        }

        carrierService.recordDiagnosticMarker(
            name,
            message: parts.joined(separator: " ")
        )
    }

    func refreshConnectionAfterAppBecameActive() {
        guard hasStarted, sendState != .sending, !connectionState.isConnected else {
            return
        }

        stopCarrierService()
        hasStarted = false
        start()
    }

    /// Same rule as Android: stop searching at once, keep established sessions for the background
    /// grace, then disconnect them all.
    private func handleAppDidEnterBackground() {
        isInForeground = false
        updateFocusWatch()
        saveEditorTextNow()
        cancelBackgroundStop()
        foregroundRecovery.didEnterBackground(at: Date())
        receiversAtBackground = connectedReceivers

        guard hasStarted, sendState != .sending else {
            return
        }

        carrierService.suspendSearch()
        carrierService.recordDiagnosticMarker(
            "app.backgroundGraceStarted",
            message: "Stopped searching; will disconnect after \(backgroundDisconnectGraceSeconds) seconds in background."
        )

        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "TypeCarrier.backgroundGrace") { [weak self] in
            // The system is out of background time before the grace ended: disconnect now.
            MainActor.assumeIsolated {
                self?.disconnectAfterBackgroundGrace()
                self?.endBackgroundTask()
            }
        }
        let graceSeconds = backgroundDisconnectGraceSeconds
        backgroundStopTask = Task { @MainActor [weak self] in
            let nanoseconds = UInt64(max(0, graceSeconds) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard !Task.isCancelled else { return }
            self?.disconnectAfterBackgroundGrace()
            self?.endBackgroundTask()
        }
    }

    /// Dial as soon as the app starts coming back rather than after it finishes activating; the
    /// connect then overlaps the system's foreground transition. didBecomeActive still runs the
    /// usual recovery decision and finds the sender already started.
    private func handleAppWillEnterForeground() {
        isInForeground = true
        updateFocusWatch()
        cancelBackgroundStop()
        guard sendState != .sending else { return }
        if hasStarted {
            carrierService.resumeSearch()
        } else {
            start()
            carrierService.recordDiagnosticMarker(
                "app.earlyForegroundStart",
                message: "Started connecting on willEnterForeground."
            )
        }
        holdReceiversLostInBackground()
    }

    /// Receivers lost while in the background keep looking connected through the silent-reconnect
    /// grace, as on Android, instead of flashing "searching" on return.
    private func holdReceiversLostInBackground() {
        let connectedIDs = Set(connectedReceivers.map(\.id))
        let intended = Set(carrierService.disconnectedReceiverIDs.map(CarrierV2Client.peerID(forDeviceID:)))
        let lost = receiversAtBackground.filter { !connectedIDs.contains($0.id) && !intended.contains($0.id) }
        receiversAtBackground = []
        reconnectHold.hold(lost)
    }

    private func handleAppDidBecomeActive() {
        cleanOutgoingHistory()
        cancelBackgroundStop()

        let action = foregroundRecovery.didBecomeActive(
            at: Date(),
            hasStarted: hasStarted,
            isSending: sendState == .sending,
            isConnected: connectionState.isConnected
        )
        switch action {
        case .none:
            return
        case .resumeFastPath(let message):
            carrierService.recordDiagnosticMarker(
                "app.resumeFastPath",
                message: message
            )
            // Same check as Android: a session silent past the heartbeat is repaired quietly now
            // rather than failing the first send.
            carrierService.reconnectSilentSessions()
            return
        case .resumeFreshConnect(let restartsExistingService, let message):
            carrierService.recordDiagnosticMarker(
                "app.resumeFreshConnect",
                message: message
            )
            startResumeRecovery(restartsExistingService: restartsExistingService)
            return
        }
    }

    private func handleConnectionStateChanged(_ state: ConnectionState) {
        guard sendState != .sending else {
            return
        }

        let action = foregroundRecovery.didChangeConnectionState(
            isConnected: state.isConnected,
            // A search that timed out is waiting for the person to retry, not a failure to recover from.
            isIdleOrFailed: state == .idle || (state.isFailed && !carrierService.searchTimedOut),
            displayText: state.displayText
        )
        switch action {
        case .none:
            return
        case .resumeFreshRetry(let message):
            carrierService.recordDiagnosticMarker(
                "app.resumeFreshRetry",
                message: message
            )
            startResumeRecovery(restartsExistingService: true, keepsRetryBudget: true)
        }
    }

    private func startResumeRecovery(restartsExistingService: Bool, keepsRetryBudget: Bool = false) {
        if !restartsExistingService, hasStarted {
            // The early foreground start already ran: nothing to recover if it connected, and a
            // search that timed out meanwhile (it can fire as the app wakes) starts again.
            if connectionState.isConnected { return }
            carrierService.retrySearch()
        }
        foregroundRecovery.beginResumeRecovery(
            restartsExistingService: restartsExistingService,
            keepsRetryBudget: keepsRetryBudget
        )
        // A reconnect the person did not ask for: whoever looked connected stays so through the grace.
        var stillShown = connectedReceivers
        for peer in reconnectHold.heldPeers where !stillShown.contains(where: { $0.id == peer.id }) {
            stillShown.append(peer)
        }
        if restartsExistingService, hasStarted {
            stopCarrierService()
            hasStarted = false
        }

        sendState = .idle
        start()
        reconnectHold.hold(stillShown)
    }

    private func handleAppWillTerminate() {
        cancelBackgroundStop()
        endBackgroundTask()
        foregroundRecovery.didTerminate()

        guard hasStarted else {
            return
        }

        carrierService.recordDiagnosticMarker(
            "app.willTerminateDisconnect",
            message: "Disconnecting before app termination."
        )
        stopCarrierService()
        hasStarted = false
    }

    private func disconnectAfterBackgroundGrace() {
        guard hasStarted, foregroundRecovery.isInBackground, sendState != .sending else {
            return
        }

        stopCarrierService()
        hasStarted = false
        foregroundRecovery.didDisconnectAfterBackgroundGrace()
        carrierService.recordDiagnosticMarker(
            "app.backgroundDisconnected",
            message: "Disconnected after \(backgroundDisconnectGraceSeconds) seconds in background."
        )
    }

    private func cancelBackgroundStop() {
        backgroundStopTask?.cancel()
        backgroundStopTask = nil
        endBackgroundTask()
    }

    private func endBackgroundTask() {
        guard backgroundTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskID)
        backgroundTaskID = .invalid
    }

    func send(
        preservesActiveInputSession: Bool = false,
        postPasteAction: CarrierPostPasteAction? = nil,
        targetConfirmed: Bool = false
    ) {
        guard CarrierPayload.hasContent(text) else {
            sendState = .failed(CarrierCopy.Sender.sendEmpty)
            return
        }

        guard CarrierPayload.isWithinLengthLimit(text) else {
            failSend(CarrierCopy.Sender.sendTooLong)
            return
        }

        guard sendState != .sending else { return }
        reconcileTargets()
        guard let target = selectedTarget else {
            noticeNotConnected()
            return
        }
        let receiverIDs = connectedReceivers.map(\.id)
        // Not surely the receiver they mean, or one that surely cannot take the text: the person decides first.
        let wontLandReason = wontLandReason
        let reasonToAsk = sendTargetConfirmation.reasonToAsk(receiverIDs: receiverIDs, targetID: target.id)
        if !targetConfirmed, wontLandReason != nil || reasonToAsk != nil {
            targetConfirmationRequest = TargetConfirmationRequest(
                postPasteAction: postPasteAction,
                preservesActiveInputSession: preservesActiveInputSession
            )
            if let wontLandReason {
                carrierService.recordDiagnosticMarker("send.heldForTarget", message: "Asked before sending: target is \(wontLandReason.rawValue).")
            }
            if let reasonToAsk {
                carrierService.recordDiagnosticMarker("send.targetConfirmationShown", message: "Asked which receiver: reason=\(reasonToAsk.rawValue) target=\(target.id).")
            }
            return
        }
        sendTargetConfirmation.confirm(targetID: target.id, receiverIDs: receiverIDs)
        let textToSend = text
        let payload = CarrierPayload(text: textToSend, postPasteAction: postPasteAction)
        let now = Date()
        let record = CarrierRecord(
            payloadID: payload.id,
            kind: .outgoing,
            status: .queued,
            text: textToSend,
            createdAt: now,
            updatedAt: now,
            detail: CarrierCopy.Sender.deliveryQueued,
            targetDeviceName: target.displayName,
            targetAppName: deliveryTarget?.deliveredAppName,
            targetBundleIdentifier: deliveryTarget?.deliveredAppName == nil ? nil : deliveryTarget?.bundleIdentifier
        )

        guard let recordStore else {
            sendState = .failed("历史记录存储不可用")
            return
        }

        do {
            try recordStore.upsert(record)
            syncRecords()
        } catch {
            sendState = .failed("保存历史记录失败：\(error.localizedDescription)")
            return
        }

        pendingRecordID = record.id
        pendingTargetName = target.displayName
        pendingTargetID = target.id
        pendingSendPreservesActiveInputSession = preservesActiveInputSession
        pendingSendClearsEditor = true
        sendState = .sending
        deliveryConfirmationWait.begin(payloadID: payload.id, targetID: target.id) { [weak self] in
            self?.handleDeliveryConfirmationTimeout()
        }

        do {
            try carrierService.send(.text(
                payload,
                sender: CarrierDeviceIdentity(displayName: senderDisplayName, deviceID: senderDeviceID)
            ), to: target.id)
            updateRecord(
                id: record.id,
                status: .sent,
                detail: CarrierCopy.Sender.deliverySent
            )
        } catch {
            deliveryConfirmationWait.cancel()
            pendingRecordID = nil
            pendingSendPreservesActiveInputSession = false
            // Known send errors carry copy; anything else is raw and only goes to diagnostics.
            let message = (error as? CarrierServiceError)?.errorDescription ?? CarrierCopy.Sender.sendFailed
            carrierService.recordDiagnosticMarker("send.failed", message: String(describing: error))
            updateRecord(
                id: record.id,
                status: .failed,
                detail: message
            )
            failSend(message)
            reconcileTargets()
        }
    }

    /// Nothing was sent and the capsule already shows there is no connection, so this is only a
    /// short notice; the text stays in the editor.
    private func noticeNotConnected() {
        sendState = .idle
        operationNotice = OperationNotice(text: CarrierCopy.Sender.sendNoConnection)
    }

    private func failSend(_ message: String) {
        sendState = .failed(message)
        sendFailureMessage = message
    }

    func saveDraft(preservesActiveInputSession: Bool = false) {
        guard CarrierPayload.hasContent(text) else {
            sendState = .failed(CarrierCopy.Sender.sendEmpty)
            return
        }

        guard draftCount < Self.maximumDraftCount else {
            draftLimitErrorMessage = Self.draftLimitMessage
            return
        }

        let now = Date()
        let record = CarrierRecord(
            kind: .draft,
            status: .draft,
            text: text,
            createdAt: now,
            updatedAt: now,
            detail: "已保存草稿"
        )

        guard let recordStore else {
            sendState = .failed("历史记录存储不可用")
            return
        }

        do {
            try recordStore.upsert(record)
            syncRecords()
            sendState = .idle
            operationNotice = OperationNotice(text: CarrierCopy.Sender.noticeDraftSaved)
            editorOrigin = nil
            if EditorTextReplacementPolicy.shouldClearEditorAfterDraftSave(succeeded: true) {
                replaceEditorText(
                    "",
                    resetsHistory: true,
                    rebuildsEditorWhenEmptying: !preservesActiveInputSession
                )
            }
        } catch {
            sendState = .failed("保存草稿失败：\(error.localizedDescription)")
        }
    }

    /// Writes the editor text now: on leaving the editor, being interrupted, going to the
    /// background and quitting. Unchanged text is not written again.
    func saveEditorTextNow() {
        editorAutosaveTask?.cancel()
        editorAutosaveTask = nil
        editorAutosaveSchedule.didSave()

        guard let editorAutosave else { return }
        do {
            try editorAutosave.save(text)
        } catch {
            carrierService.recordDiagnosticMarker(
                "editor.autosaveFailed",
                message: "Could not save editor text: \(error.localizedDescription)"
            )
        }
    }

    private func scheduleEditorTextSave() {
        let deadline = editorAutosaveSchedule.saveDeadline(afterChangeTo: text, at: Date())
        editorAutosaveTask?.cancel()
        let delay = deadline.timeIntervalSinceNow
        guard delay > 0 else {
            saveEditorTextNow()
            return
        }

        editorAutosaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.saveEditorTextNow()
        }
    }

    func dismissDraftLimitError() {
        draftLimitErrorMessage = nil
    }

    /// A record waiting for the person to choose what happens to the text already in the editor.
    struct RecordLoad {
        let record: CarrierRecord
        /// The editor text when asked, so the alert keeps showing it while it fades out.
        let editorText: String
    }

    /// Puts a draft or a sent record into the editor. Returns whether it is there now; otherwise
    /// `recordToLoad` waits for the person to choose, or a message says why not.
    func loadIntoEditor(_ record: CarrierRecord) -> Bool {
        guard !EditorRecordLoad.asksFirst(editorText: text, loading: record.text, isSending: sendState == .sending) else {
            recordToLoad = RecordLoad(record: record, editorText: text)
            return false
        }
        return replaceEditor(with: record, keeping: nil)
    }

    func cancelLoading() {
        recordToLoad = nil
    }

    /// Saves the editor text as a draft, then loads the record.
    func saveDraftAndLoad(_ record: CarrierRecord) -> Bool {
        recordToLoad = nil
        guard replaceEditor(with: record, keeping: EditorRecordLoad.draft(editorText: text, origin: editorOrigin)) else { return false }
        operationNotice = OperationNotice(text: CarrierCopy.Sender.noticeDraftSaved)
        return true
    }

    /// Loads the record and drops the editor text. Undo brings that text back.
    func replaceEditorText(with record: CarrierRecord) -> Bool {
        recordToLoad = nil
        return replaceEditor(with: record, keeping: nil, canUndo: true)
    }

    /// Adds the record after the editor text.
    func appendToEditor(_ record: CarrierRecord) -> Bool {
        recordToLoad = nil
        guard exchangeDraft(taking: record, keeping: nil) else { return false }
        // An ordinary edit, so it can be undone.
        text = EditorRecordLoad.appending(record.text, to: text)
        editorOrigin = nil
        saveEditorTextNow()
        sendState = .idle
        return true
    }

    private func replaceEditor(with record: CarrierRecord, keeping draft: CarrierRecord?, canUndo: Bool = false) -> Bool {
        guard exchangeDraft(taking: record, keeping: draft) else { return false }
        if canUndo { textHistory.recordChange(from: text, to: record.text) }
        replaceEditorText(record.text, resetsHistory: !canUndo)
        editorOrigin = record
        // The draft is no longer on disk, so its text must be.
        saveEditorTextNow()
        if sendState == .sending {
            pendingSendClearsEditor = false
        } else {
            sendState = .idle
        }
        return true
    }

    /// Takes a loaded draft out of the drafts and puts `draft` in. Changes nothing when it fails.
    private func exchangeDraft(taking record: CarrierRecord, keeping draft: CarrierRecord?) -> Bool {
        do {
            guard let recordStore else { throw CocoaError(.fileWriteUnknown) }
            try recordStore.exchangeDraft(removing: record.kind == .draft ? record.id : nil, adding: draft)
            syncRecords()
            return true
        } catch ComposerRecordStoreError.draftLimitReached {
            draftLimitErrorMessage = Self.draftLimitMessage
        } catch {
            operationNotice = OperationNotice(text: CarrierCopy.Sender.noticeDraftSaveFailed)
            carrierService.recordDiagnosticMarker("draft.exchangeFailed", message: String(describing: error))
        }
        return false
    }

    func copy(_ record: CarrierRecord) {
        UIPasteboard.general.string = record.text
        operationNotice = OperationNotice(text: CarrierCopy.Sender.noticeCopied)
    }

    func copyText() {
        guard hasEditorText else {
            return
        }

        UIPasteboard.general.string = text
        operationNotice = OperationNotice(text: CarrierCopy.Sender.noticeCopied)
    }

    func clearText(preservesActiveInputSession: Bool = false) {
        guard hasEditorText else {
            return
        }

        textHistory.recordChange(from: text, to: "")
        replaceEditorText("", rebuildsEditorWhenEmptying: !preservesActiveInputSession)
        sendState = .idle
    }

    func undoTextChange(preservesActiveInputSession: Bool = false) {
        guard let previous = textHistory.undo(current: text) else {
            return
        }

        replaceEditorTextAfterUndoRedo(
            previous,
            rebuildsEditorWhenEmptying: !preservesActiveInputSession
        )
        sendState = .idle
    }

    func redoTextChange(preservesActiveInputSession: Bool = false) {
        guard let next = textHistory.redo(current: text) else {
            return
        }

        replaceEditorTextAfterUndoRedo(
            next,
            rebuildsEditorWhenEmptying: !preservesActiveInputSession
        )
        sendState = .idle
    }

    func delete(_ record: CarrierRecord) {
        guard let recordStore else {
            sendState = .failed("历史记录存储不可用")
            return
        }

        do {
            try recordStore.delete(id: record.id)
            syncRecords()
        } catch {
            sendState = .failed("删除历史记录失败：\(error.localizedDescription)")
        }
    }

    func deleteAllDrafts() {
        guard let recordStore else {
            sendState = .failed("历史记录存储不可用")
            return
        }

        do {
            try recordStore.clearDrafts()
            syncRecords()
        } catch {
            sendState = .failed("清空草稿失败：\(error.localizedDescription)")
        }
    }

    func deleteAllOutgoingHistory() {
        guard let recordStore else {
            sendState = .failed("历史记录存储不可用")
            return
        }
        do {
            try recordStore.clearHistory()
            syncRecords()
        } catch {
            sendState = .failed("清空历史记录失败：\(error.localizedDescription)")
        }
    }

    func setHistoryRetention(_ retention: SendHistoryRetention) {
        guard let recordStore else {
            historyRetentionErrorMessage = "历史记录存储不可用"
            return
        }
        do {
            try recordStore.setRetention(retention)
            historyRetention = recordStore.retention
            historyRetentionErrorMessage = nil
            syncRecords()
        } catch {
            historyRetentionErrorMessage = "更新历史保留设置失败：\(error.localizedDescription)"
        }
    }

    private func cleanOutgoingHistory() {
        guard let recordStore else { return }
        do {
            try recordStore.cleanHistory()
            syncRecords()
            historyRetentionErrorMessage = nil
        } catch {
            historyRetentionErrorMessage = "清理历史记录失败：\(error.localizedDescription)"
        }
    }

    private func handle(_ envelope: CarrierEnvelope, sourceID: String?) {
        if envelope.kind == .target, let target = envelope.target, let sourceID {
            if receiverTargets[sourceID] != target { receiverTargets[sourceID] = target }
            return
        }
        if envelope.kind == .ack, let ackID = envelope.ackID,
           deliveryConfirmationWait.confirm(payloadID: ackID, sourceID: sourceID) {
            finishPendingSend(
                status: .received,
                detail: CarrierCopy.Sender.deliveryReceived,
                pasteStatus: .received
            )
        } else if envelope.kind == .receipt, let receipt = envelope.receipt,
                  deliveryConfirmationWait.confirm(payloadID: receipt.payloadID, sourceID: sourceID) {
            if let detail = receipt.detail {
                carrierService.recordDiagnosticMarker("send.receiptDetail", message: detail)
            }
            finishPendingSend(
                status: .received,
                detail: CarrierCopy.Sender.deliveryReceived,
                pasteStatus: receipt.pasteStatus
            )
        }
    }

    private func handleDeliveryConfirmationTimeout() {
        let detail = CarrierCopy.Sender.sendNoReceipt
        if let pendingRecordID {
            updateRecord(id: pendingRecordID, status: .failed, detail: detail)
        }
        pendingRecordID = nil
        pendingSendPreservesActiveInputSession = false
        failSend(detail)
        reconcileTargets()
    }

    private func finishPendingSend(
        status: CarrierRecord.Status,
        detail: String,
        pasteStatus: CarrierDeliveryReceipt.PasteStatus? = nil
    ) {
        if let pendingRecordID {
            updateRecord(id: pendingRecordID, status: status, detail: detail)
        }

        pendingRecordID = nil
        sendState = .idle
        if let pendingTargetName {
            operationNotice = OperationNotice(
                text: CarrierCopy.Sender.noticeDelivered(device: pendingTargetName),
                highlight: pendingTargetName,
                // The app in front now, not when the send began: the receiver pastes right after
                // its receipt, and reports app changes on the same connection.
                app: pendingTargetID.flatMap { receiverTargets[$0]?.deliveredAppName }
            )
        }
        pendingTargetName = nil
        pendingTargetID = nil

        if pendingSendClearsEditor, let pasteStatus, EditorTextReplacementPolicy.shouldClearEditorAfterDeliveryReceipt(pasteStatus) {
            let rebuildsEditorWhenEmptying = !pendingSendPreservesActiveInputSession
            pendingSendPreservesActiveInputSession = false
            editorOrigin = nil
            replaceEditorText(
                "",
                resetsHistory: true,
                rebuildsEditorWhenEmptying: rebuildsEditorWhenEmptying
            )
        } else {
            pendingSendPreservesActiveInputSession = false
        }
    }

    private func updateRecord(id: UUID, status: CarrierRecord.Status, detail: String?) {
        guard var record = records.first(where: { $0.id == id }) else {
            return
        }

        record.status = status
        record.detail = detail
        record.updatedAt = Date()

        guard let recordStore else {
            sendState = .failed("历史记录存储不可用")
            return
        }

        do {
            try recordStore.upsert(record)
            syncRecords()
        } catch {
            sendState = .failed("更新历史记录失败：\(error.localizedDescription)")
        }
    }

    private func syncRecords() {
        records = recordStore?.records ?? []
        #if DEBUG
        if let debugScenario { records = debugScenario.sampleRecords + records }
        #endif
    }

    private func replaceEditorText(
        _ newText: String,
        resetsHistory: Bool = false,
        rebuildsEditorWhenEmptying: Bool = true
    ) {
        let previousText = text
        let previousGeneration = editorResetGeneration
        shouldRecordTextChange = false
        text = newText
        shouldRecordTextChange = true
        editorResetGeneration = EditorTextReplacementPolicy.nextEditorGeneration(
            currentText: previousText,
            newText: newText,
            currentGeneration: editorResetGeneration,
            rebuildsWhenEmptying: rebuildsEditorWhenEmptying
        )
        recordEditorTextReplacementDiagnostic(
            source: "replaceEditorText",
            previousTextLength: previousText.count,
            newTextLength: newText.count,
            previousGeneration: previousGeneration,
            newGeneration: editorResetGeneration,
            rebuildsEditorWhenEmptying: rebuildsEditorWhenEmptying
        )

        if resetsHistory {
            textHistory.reset()
        }
    }

    private func replaceEditorTextAfterUndoRedo(
        _ newText: String,
        rebuildsEditorWhenEmptying: Bool = true
    ) {
        let previousText = text
        let previousGeneration = editorResetGeneration
        shouldRecordTextChange = false
        text = newText
        shouldRecordTextChange = true
        editorResetGeneration = EditorTextReplacementPolicy.nextEditorGenerationAfterUndoRedo(
            currentText: previousText,
            newText: newText,
            currentGeneration: editorResetGeneration,
            rebuildsWhenEmptying: rebuildsEditorWhenEmptying
        )
        recordEditorTextReplacementDiagnostic(
            source: "replaceEditorTextAfterUndoRedo",
            previousTextLength: previousText.count,
            newTextLength: newText.count,
            previousGeneration: previousGeneration,
            newGeneration: editorResetGeneration,
            rebuildsEditorWhenEmptying: rebuildsEditorWhenEmptying
        )
    }

    private func recordEditorTextReplacementDiagnostic(
        source: String,
        previousTextLength: Int,
        newTextLength: Int,
        previousGeneration: Int,
        newGeneration: Int,
        rebuildsEditorWhenEmptying: Bool
    ) {
        carrierService.recordDiagnosticMarker(
            "editor.modelTextReplaced",
            message: [
                "source=\(source)",
                "previousLength=\(previousTextLength)",
                "newLength=\(newTextLength)",
                "previousGeneration=\(previousGeneration)",
                "newGeneration=\(newGeneration)",
                "rebuildsEditorWhenEmptying=\(rebuildsEditorWhenEmptying)",
                "hasEditorText=\(hasEditorText)",
                "canSend=\(canSend)",
                "canSaveDraft=\(canSaveDraft)",
                "sendState=\(sendState.diagnosticName)"
            ].joined(separator: " ")
        )
    }
}

#if DEBUG
/// Debug builds only: a made-up connection state for screenshots, chosen with the launch argument
/// `-TCDebugScenario <name>`. It only changes what the composer shows; nothing is stored or sent.
enum ComposerDebugScenario: String {
    case notFound, connecting, connected, reconnecting, sendFailed
    /// Two receivers connected and the send-and-Return confirmation open, for screenshots.
    case confirmTarget
    /// The same with the focus outside a text field, and with the screen locked and sensing off.
    case confirmTargetNotEditable, confirmTargetLocked
    /// The delivered notice with the app, with long names, and with the device only.
    case delivered, deliveredLongName, deliveredDeviceOnly
    /// The receiver's front app and focus, one per state, for screenshots.
    case targetEditable, targetUnknown, targetNotEditable, targetSecure, targetLocked, targetLongName
    /// The front app only, input sensing off (the default).
    case targetAppOnly
    /// Three receivers, each with its own front app; switching the device switches the app.
    case targetMultiDevice
    /// Not connected with one or several unpaired Macs nearby, and nothing found on a phone that
    /// never paired.
    case nearbyOne, nearbyMany, notFoundNeverPaired
    /// Connected, with one or several unpaired Macs nearby.
    case connectedNearbyOne, connectedNearbyMany

    var nearbyMacs: [CarrierV2DiscoveredReceiver] {
        let all = [
            CarrierV2DiscoveredReceiver(id: "debug-nearby-1", name: "客厅的 iMac"),
            CarrierV2DiscoveredReceiver(id: "debug-nearby-2", name: "设计组的 MacBook Pro 16 英寸"),
            CarrierV2DiscoveredReceiver(id: "debug-nearby-3", name: "会议室里的那台 Mac mini"),
        ]
        switch self {
        case .nearbyOne, .connectedNearbyOne, .targetLongName: return [all[0]]
        case .nearbyMany, .connectedNearbyMany: return all
        default: return []
        }
    }

    var showsConfirmation: Bool {
        [.confirmTarget, .confirmTargetNotEditable, .confirmTargetLocked].contains(self)
    }

    static let sampleDevice = "MacBook Pro"
    static let sampleReceivers = [
        // Long names on purpose: the confirmation card has to fit them.
        CarrierPeer(id: "v2:debug-macbook-pro", displayName: "设计组的 MacBook Pro debug", role: .receiver),
        CarrierPeer(id: "v2:debug-mac-mini", displayName: "会议室里的那台 Mac mini", role: .receiver),
    ]

    static let multiDeviceReceivers = [
        CarrierPeer(id: "v2:debug-studio", displayName: "工作室 MacBook Pro", role: .receiver),
        CarrierPeer(id: "v2:debug-home", displayName: "家里的 Mac mini", role: .receiver),
        CarrierPeer(id: "v2:debug-design", displayName: "设计组的 MacBook Pro 16 英寸", role: .receiver),
    ]
    static let multiDeviceTargets: [String: DeliveryTarget] = [
        "v2:debug-studio": DeliveryTarget(state: .editable, appName: "微信", bundleIdentifier: "com.tencent.xinWeChat"),
        "v2:debug-home": DeliveryTarget(state: .locked, appName: "loginwindow", bundleIdentifier: "com.apple.loginwindow"),
        "v2:debug-design": DeliveryTarget(state: .unknown, appName: "Visual Studio Code", bundleIdentifier: "com.microsoft.VSCode"),
    ]

    var status: ComposerStore.ConnectionStatus {
        switch self {
        case .notFound, .notFoundNeverPaired: .notFound
        case .nearbyOne, .nearbyMany: .idle
        case .connecting, .reconnecting: .connecting
        default: .connected
        }
    }

    var headerText: String {
        switch self {
        case .notFound, .notFoundNeverPaired: CarrierCopy.Sender.searchTimedOutTitle
        case .nearbyOne, .nearbyMany: "未连接"
        case .reconnecting: CarrierCopy.Sender.connectReconnecting(device: Self.sampleDevice)
        case .targetLongName: "设计组的 MacBook Pro 16 英寸"
        default: Self.sampleDevice
        }
    }

    var sampleTarget: DeliveryTarget? {
        switch self {
        case .targetEditable, .confirmTarget, .delivered: DeliveryTarget(state: .editable, appName: "微信", bundleIdentifier: "com.tencent.xinWeChat")
        case .targetUnknown: DeliveryTarget(state: .unknown, appName: "Claude", bundleIdentifier: "com.anthropic.claudefordesktop")
        case .targetNotEditable, .confirmTargetNotEditable: DeliveryTarget(state: .notEditable, appName: "访达", bundleIdentifier: "com.apple.finder")
        case .targetSecure: DeliveryTarget(state: .secureField, appName: "Safari 浏览器", bundleIdentifier: "com.apple.Safari")
        case .targetLocked, .confirmTargetLocked: DeliveryTarget(state: .locked, appName: "loginwindow", bundleIdentifier: "com.apple.loginwindow")
        case .targetLongName: DeliveryTarget(state: .notEditable, appName: "Visual Studio Code", bundleIdentifier: "com.microsoft.VSCode")
        case .targetAppOnly, .connectedNearbyOne, .connectedNearbyMany: DeliveryTarget(state: .unknown, appName: "Claude", bundleIdentifier: "com.anthropic.claudefordesktop")
        case .targetMultiDevice: Self.multiDeviceTargets["v2:debug-studio"]
        default: nil
        }
    }

    /// History rows in every status, kept in memory only.
    var sampleRecords: [CarrierRecord] {
        guard self == .sendFailed else { return [] }
        let now = Date()
        return [
            CarrierRecord(kind: .outgoing, status: .failed, text: "示例：没有收到接收端确认的一条", createdAt: now, updatedAt: now),
            CarrierRecord(kind: .outgoing, status: .queued, text: "示例：正在发出的一条", createdAt: now, updatedAt: now.addingTimeInterval(-60)),
            CarrierRecord(kind: .outgoing, status: .sent, text: "示例：已发出、等待确认的一条", createdAt: now, updatedAt: now.addingTimeInterval(-120)),
            CarrierRecord(kind: .outgoing, status: .received, text: "示例：已送达的一条，只显示时间", createdAt: now, updatedAt: now.addingTimeInterval(-180)),
        ]
    }
}

extension ComposerStore {
    var debugScenario: ComposerDebugScenario? {
        UserDefaults.standard.string(forKey: "TCDebugScenario").flatMap(ComposerDebugScenario.init(rawValue:))
    }

    fileprivate func applyDebugScenario() {
        guard let debugScenario else { return }
        syncRecords()
        if debugScenario == .targetMultiDevice { receiverTargets = ComposerDebugScenario.multiDeviceTargets }
        inputSensingEnabled = debugScenario.sampleTarget != nil && debugScenario != .targetAppOnly && debugScenario != .confirmTargetLocked
        if debugScenario.sampleTarget != nil { text = "示例：要发到 Mac 上的一段文字" }
        if debugScenario == .targetMultiDevice {
            targetSelection.reconcile(connected: ComposerDebugScenario.multiDeviceReceivers)
            if let first = ComposerDebugScenario.multiDeviceReceivers.first { targetSelection.select(first, connected: ComposerDebugScenario.multiDeviceReceivers) }
        }
        if debugScenario == .targetLongName {
            // Two receivers, so the device picker's chevron shows next to a long name.
            targetSelection.reconcile(connected: ComposerDebugScenario.sampleReceivers)
        }
        if debugScenario == .sendFailed {
            sendState = .failed(CarrierCopy.Sender.sendNoReceipt)
            sendFailureMessage = CarrierCopy.Sender.sendNoReceipt
        }
        if [.delivered, .deliveredLongName, .deliveredDeviceOnly].contains(debugScenario) {
            let isLong = debugScenario == .deliveredLongName
            let device = isLong ? "设计组的 MacBook Pro 16 英寸" : ComposerDebugScenario.sampleDevice
            // Again and again, since a notice only stays for a moment.
            Task { [weak self] in
                while let self {
                    try? await Task.sleep(for: .seconds(1.5))
                    self.operationNotice = OperationNotice(
                        text: CarrierCopy.Sender.noticeDelivered(device: device),
                        highlight: device,
                        app: debugScenario == .deliveredDeviceOnly ? nil : isLong ? "Visual Studio Code" : "微信"
                    )
                }
            }
        }
        if debugScenario.showsConfirmation {
            targetSelection.reconcile(connected: ComposerDebugScenario.sampleReceivers)
            // After the first frame, or the dialog would not be presented.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.targetConfirmationRequest = TargetConfirmationRequest(postPasteAction: .pressReturn, preservesActiveInputSession: false)
            }
        }
    }
}
#endif

struct TargetConfirmationRequest: Identifiable, Equatable {
    let id = UUID()
    let postPasteAction: CarrierPostPasteAction?
    let preservesActiveInputSession: Bool

    /// Why the selected receiver surely cannot take the text; nil when it may.
    static func wontLandMessage(_ reason: DeliveryTarget.State?) -> String? {
        switch reason {
        case .locked: CarrierCopy.Sender.sendHoldLocked
        case .secureField: CarrierCopy.Sender.sendHoldSecureField
        case .notEditable: CarrierCopy.Sender.sendHoldNotEditable
        case .editable, .unknown, nil: nil
        }
    }

    func title(device: String) -> String {
        postPasteAction == .pressReturn
            ? CarrierCopy.Sender.sendConfirmTargetWithReturn(device: device)
            : CarrierCopy.Sender.sendConfirmTarget(device: device)
    }
}

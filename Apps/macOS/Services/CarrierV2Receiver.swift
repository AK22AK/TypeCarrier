import Foundation
import Network
import TypeCarrierCore

/// Receives from paired devices over protocol v2 (Network.framework + Noise). It listens on one TCP
/// port, advertises `_typecarrier-v2._tcp` over Bonjour, and runs a `CarrierV2Link` per connection.
@MainActor
final class CarrierV2Receiver: ObservableObject {
    typealias EnvelopeHandler = (
        _ envelope: CarrierEnvelope,
        _ deviceName: String,
        _ deviceID: String,
        _ reply: @escaping (CarrierEnvelope) -> Void
    ) -> Void

    enum ListenerState: Equatable {
        case stopped
        case listening(port: UInt16?)
        case failed(String)
    }

    struct PendingPairing: Equatable, Identifiable {
        let id: ObjectIdentifier
        let code: String
        let deviceName: String
        let platform: CarrierHello.Platform
    }

    static let serviceType = "_typecarrier-v2._tcp"
    static let defaultPort: NWEndpoint.Port = 17642
    static let deviceIDTXTKey = "id"
    private static let deviceIDDefaultsKey = "CarrierV2DeviceID"

    @Published private(set) var state: ListenerState = .stopped
    @Published private(set) var connectedDeviceNames: [String] = []
    @Published private(set) var connectedDevices: [ReceiverConnectedDevice] = []
    @Published private(set) var connectedDeviceIDs: Set<String> = []
    @Published private(set) var pendingPairing: PendingPairing?
    @Published private(set) var pairedDevices: [CarrierV2PairedDevice] = []
    @Published private(set) var lastErrorMessage: String?

    let deviceID: String
    private var displayName: String
    private let trustStore: CarrierV2TrustStore
    private let diagnosticLogStore: CarrierDiagnosticLogStore?
    private var identity: CarrierV2Identity?
    private var listener: NWListener?
    private var links: [ObjectIdentifier: CarrierV2Link] = [:]
    private var envelopeHandler: EnvelopeHandler?
    private var restartTask: Task<Void, Never>?
    /// The port the next listener binds. Each start tries `defaultPort` first.
    private var listenerPort: NWEndpoint.Port = defaultPort
    /// How many times this start found `defaultPort` busy.
    private var defaultPortBusyCount = 0
    /// The system-assigned port last used when `defaultPort` stayed busy, tried before a new one.
    private var fallbackPort: NWEndpoint.Port?
    /// Held while listening so App Nap does not delay accepting a phone's connection.
    private var appNapActivity: NSObjectProtocol?
    private let frontAppWatcher = FrontAppWatcher()
    /// The app a paste would land in now, as last sent to watching phones.
    private var currentTarget: DeliveryTarget?
    /// Sessions whose phone asked to know whether the focus takes text. The focus is read only
    /// while there is one.
    private var focusWatchers: Set<ObjectIdentifier> = []

    init(
        displayName: String,
        trustStore: CarrierV2TrustStore = CarrierV2TrustStore(),
        deviceID: String = CarrierV2Receiver.resolveDeviceID(),
        diagnosticLogFileURL: URL? = nil
    ) {
        self.displayName = displayName
        self.trustStore = trustStore
        self.deviceID = deviceID
        diagnosticLogStore = diagnosticLogFileURL.flatMap { try? CarrierDiagnosticLogStore(fileURL: $0) }
        pairedDevices = (try? trustStore.pairedDevices()) ?? []
    }

    func start(onEnvelope: @escaping EnvelopeHandler) {
        envelopeHandler = onEnvelope
        guard listener == nil else { return }
        do {
            identity = CarrierV2Identity(
                staticKey: try trustStore.identityKey(),
                info: CarrierV2DeviceInfo(deviceID: deviceID, deviceName: displayName),
                platform: .macOS,
                capabilities: [CarrierHello.capabilityReceivePaste, CarrierHello.capabilityReceipt, CarrierHello.capabilityTargetFocus]
            )
        } catch {
            fail("无法读取钥匙串中的设备密钥：\(error.localizedDescription)")
            return
        }
        listenerPort = Self.defaultPort
        defaultPortBusyCount = 0
        if appNapActivity == nil {
            appNapActivity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                reason: "Receiving text from paired devices"
            )
        }
        startListener()
        frontAppWatcher.start { [weak self] target in
            self?.publish(target)
        }
    }

#if DEBUG
    /// Debug builds launched with TYPECARRIER_V2_AUTOPAIR=1 accept the first pairing code without
    /// a click, so simulator runs and soak scripts can pair unattended.
    private static var autoPairsForTesting: Bool {
        ProcessInfo.processInfo.environment["TYPECARRIER_V2_AUTOPAIR"] == "1"
    }
#endif

    func stop() {
        frontAppWatcher.stop()
        currentTarget = nil
        focusWatchers = []
        restartTask?.cancel()
        restartTask = nil
        listener?.cancel()
        listener = nil
        links.values.forEach { $0.close() }
        links = [:]
        pendingPairing = nil
        updateConnectedDevices()
        state = .stopped
        if let appNapActivity {
            ProcessInfo.processInfo.endActivity(appNapActivity)
            self.appNapActivity = nil
        }
        record("v2.listener.stop", message: "Stopped v2 receiver.")
    }

    func restart() {
        let handler = envelopeHandler
        stop()
        if let handler {
            start(onEnvelope: handler)
        }
    }

    /// Phones learn this Mac's name when a session is set up, so established sessions are closed:
    /// the phones reconnect quietly with the new name, as after any drop, and pairing stays.
    /// A link still pairing or handshaking is left alone.
    func updateDisplayName(_ name: String) {
        guard name != displayName else { return }
        displayName = name
        if let identity {
            self.identity = CarrierV2Identity(
                staticKey: identity.staticKey,
                info: CarrierV2DeviceInfo(deviceID: deviceID, deviceName: name),
                platform: identity.platform,
                capabilities: identity.capabilities
            )
        }
        listener?.service = makeService()
        let established = links.values.filter(\.isEstablished)
        record("v2.displayName.updated", message: "Renamed; closing \(established.count) session(s) so phones reconnect.")
        established.forEach { $0.close() }
    }

    /// The port a phone types in "手动添加设备" when discovery fails.
    var manualConnectionPort: String {
        if case .listening(let listeningPort?) = state {
            return String(listeningPort)
        }
        return String(Self.defaultPort.rawValue)
    }

    /// This Mac's IPv4 addresses for "手动添加设备", local network first. A VPN tunnel address only
    /// works when the phone is on the same VPN, so it is marked.
    var manualConnectionAddresses: [(address: String, isVPN: Bool)] {
        Self.localIPv4Addresses().map { ($0.address, $0.isTunnel) }
    }

    private static func localIPv4Addresses() -> [LocalIPv4Address] {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0, let firstInterface = interfaces else {
            return []
        }
        defer { freeifaddrs(interfaces) }

        var addresses: [LocalIPv4Address] = []
        var current: UnsafeMutablePointer<ifaddrs>? = firstInterface
        while let interface = current {
            defer { current = interface.pointee.ifa_next }

            let flags = Int32(interface.pointee.ifa_flags)
            guard flags & IFF_UP == IFF_UP,
                  flags & IFF_LOOPBACK == 0,
                  interface.pointee.ifa_addr.pointee.sa_family == UInt8(AF_INET) else {
                continue
            }

            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                interface.pointee.ifa_addr,
                socklen_t(interface.pointee.ifa_addr.pointee.sa_len),
                &hostname,
                socklen_t(hostname.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            if result == 0 {
                addresses.append(LocalIPv4Address(
                    interfaceName: String(cString: interface.pointee.ifa_name),
                    address: String(cString: hostname)
                ))
            }
        }

        return Dictionary(grouping: addresses, by: { "\($0.interfaceName)|\($0.address)" })
            .compactMap { $0.value.first }
            .sorted()
    }

    // MARK: - Pairing

    func confirmPendingPairing() {
        guard let pendingPairing, let link = links[pendingPairing.id] else { return }
        link.confirmPairing()
    }

    func rejectPendingPairing() {
        guard let pendingPairing, let link = links[pendingPairing.id] else { return }
        self.pendingPairing = nil
        link.rejectPairing()
    }

    func unpair(deviceID: String) {
        guard let device = pairedDevices.first(where: { $0.deviceID == deviceID }) else { return }
        try? trustStore.unpair(deviceID: deviceID)
        pairedDevices = (try? trustStore.pairedDevices()) ?? []
        for link in links.values where link.peer?.publicKey == device.publicKey {
            link.close()
        }
        record("v2.pairing.removed", message: "Removed pairing.", peerName: device.deviceName)
    }

    // MARK: - Listener

    private func startListener() {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        parameters.allowLocalEndpointReuse = true
        let port = listenerPort
        let listener: NWListener
        do {
            listener = try NWListener(using: parameters, on: port)
        } catch {
            fail(error.localizedDescription)
            return
        }
        listener.service = makeService()
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            Task { @MainActor in
                guard let self, let listener, listener === self.listener else { return }
                self.handle(state, of: listener)
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in self?.accept(connection) }
        }
        self.listener = listener
        listener.start(queue: .main)
        record("v2.listener.start", message: "Starting v2 listener on port \(port).")
    }

    private func handle(_ listenerState: NWListener.State, of listener: NWListener) {
        switch listenerState {
        case .ready:
            lastErrorMessage = nil
            state = .listening(port: listener.port?.rawValue)
            if listenerPort != Self.defaultPort { fallbackPort = listener.port }
            record("v2.listener.ready", message: "Listening on port \(listener.port.map { String($0.rawValue) } ?? "?").")
        case .failed(let error):
            self.listener = nil
            listener.cancel()
            if case .posix(let code) = error, code == .EADDRINUSE {
                handlePortInUse()
                return
            }
            fail(error.localizedDescription)
            scheduleRestart()
        default:
            break
        }
    }

    /// Picks the next port after the current one was busy. On restart (such as after wake) the
    /// listener just cancelled can still hold `defaultPort` for a moment, so wait and try it again
    /// before giving up on it; phones keep reaching a receiver whose port does not change.
    private func handlePortInUse() {
        let busyPort = listenerPort
        if busyPort == Self.defaultPort, defaultPortBusyCount < Self.defaultPortBusyRetries {
            defaultPortBusyCount += 1
            record(
                "v2.listener.portInUse",
                message: "Port \(busyPort) in use; retrying it (\(defaultPortBusyCount)/\(Self.defaultPortBusyRetries))."
            )
            restartTask?.cancel()
            restartTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: Self.defaultPortBusyDelay)
                guard !Task.isCancelled, let self, self.listener == nil, self.envelopeHandler != nil else { return }
                self.startListener()
            }
            return
        }
        // Another process holds the usual port; any port works because Bonjour advertises it.
        // Prefer the system-assigned port used last time so a remembered address stays valid.
        if busyPort == Self.defaultPort, let fallbackPort {
            listenerPort = fallbackPort
        } else {
            listenerPort = .any
        }
        record("v2.listener.portInUse", message: "Port \(busyPort) in use; trying port \(listenerPort).")
        startListener()
    }

    private static let defaultPortBusyRetries = 5
    private static let defaultPortBusyDelay: Duration = .milliseconds(200)

    private func scheduleRestart() {
        restartTask?.cancel()
        restartTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, self.listener == nil, self.envelopeHandler != nil else { return }
            self.startListener()
        }
    }

    private func makeService() -> NWListener.Service {
        var txt = NWTXTRecord()
        txt[Self.deviceIDTXTKey] = deviceID
        txt["proto"] = String(CarrierProtocolV2.version)
        return NWListener.Service(name: CarrierDeviceIdentity.serviceInstanceName(displayName), type: Self.serviceType, txtRecord: txt)
    }

    // MARK: - Connections

    private func accept(_ connection: NWConnection) {
        guard let identity else {
            connection.cancel()
            return
        }
        let session = CarrierV2Session(
            role: .responder,
            identity: identity,
            isTrusted: { [weak self] key in self?.trustStore.isTrusted(publicKey: key) ?? false },
            // A phone asks to pair and the person allows or rejects it here; one request at a time.
            // An unanswered request expires with CarrierV2Link.pairingDecisionTimeout.
            isPairingOpen: { [weak self] in
                guard let self else { return false }
                return self.pendingPairing == nil
            }
        )
        let link = CarrierV2Link(connection: connection, session: session) { [weak self] link, event in
            self?.handle(event, from: link)
        }
        links[ObjectIdentifier(link)] = link
        record("v2.connection.accepted", message: "Accepted TCP connection from \(connection.endpoint).")
        link.start()
    }

    private func handle(_ event: CarrierV2Link.Event, from link: CarrierV2Link) {
        let id = ObjectIdentifier(link)
        switch event {
        case .tcpReady:
            break
        case .pairingCodeReady(let code, let peer):
            pendingPairing = PendingPairing(id: id, code: code, deviceName: peer.info.deviceName, platform: peer.platform)
            record("v2.pairing.codeShown", message: "Waiting for the person to compare codes.", peerName: peer.info.deviceName)
#if DEBUG
            if Self.autoPairsForTesting { confirmPendingPairing() }
#endif
        case .established(let peer):
            if pendingPairing?.id == id {
                try? trustStore.pair(CarrierV2PairedDevice(
                    deviceID: peer.info.deviceID,
                    deviceName: peer.info.deviceName,
                    platform: peer.platform,
                    publicKey: peer.publicKey,
                    lastConnectedAt: Date()
                ))
                pendingPairing = nil
                record("v2.pairing.confirmed", message: "Paired.", peerName: peer.info.deviceName)
            } else {
                try? trustStore.recordConnection(publicKey: peer.publicKey, deviceName: peer.info.deviceName)
            }
            pairedDevices = (try? trustStore.pairedDevices()) ?? []
            // One live session per device: a reconnect replaces the stale one.
            for (otherID, other) in links where otherID != id && other.peer?.publicKey == peer.publicKey {
                links[otherID] = nil
                other.close()
            }
            updateConnectedDevices()
            if let currentTarget, Self.watchesTarget(peer) {
                try? link.send(.target(currentTarget))
            }
            record("v2.session.ready", message: "Session established (\(peer.platform.rawValue)).", peerName: peer.info.deviceName)
        case .received(let envelope):
            guard let peer = link.peer else { return }
            if envelope.kind == .watch {
                setWatchesFocus(envelope.watchesFocus ?? false, linkID: id, peerName: peer.info.deviceName)
                return
            }
            envelopeHandler?(envelope, peer.info.deviceName, "v2:\(peer.info.deviceID)") { [weak link] reply in
                try? link?.send(reply)
            }
        case .closed(let reason, let networkError):
            links[id] = nil
            if focusWatchers.contains(id) {
                setWatchesFocus(false, linkID: id, peerName: link.peer?.info.deviceName)
            }
            if pendingPairing?.id == id {
                pendingPairing = nil
            }
            updateConnectedDevices()
            let detail = reason.map { "reason=\($0.rawValue)" } ?? "network=\(networkError ?? "cancelled")"
            record(
                link.peer == nil ? "v2.connection.closed" : "v2.session.closed",
                message: "Closed: \(detail).",
                peerName: link.peer?.info.deviceName
            )
        }
    }

    func setUsesEnhancedDetection(_ enabled: Bool) {
        DeliveryTargetInspector.shared.usesEnhancedDetection = enabled
        frontAppWatcher.refresh()
    }

    private func publish(_ target: DeliveryTarget) {
        guard target != currentTarget else { return }
        currentTarget = target
        for link in links.values where link.isEstablished {
            guard let peer = link.peer, Self.watchesTarget(peer) else { continue }
            try? link.send(.target(target))
        }
    }

    private func setWatchesFocus(_ watches: Bool, linkID: ObjectIdentifier, peerName: String?) {
        let wasSensing = !focusWatchers.isEmpty
        if watches { focusWatchers.insert(linkID) } else { focusWatchers.remove(linkID) }
        let sensing = !focusWatchers.isEmpty
        guard sensing != wasSensing else { return }
        frontAppWatcher.sensesFocus = sensing
        record("v2.target.focus", message: sensing ? "Reading the focus for a phone." : "Stopped reading the focus.", peerName: peerName)
    }

    private static func watchesTarget(_ peer: CarrierV2Peer) -> Bool {
        peer.capabilities.contains(CarrierHello.capabilityTargetWatch)
    }

    private func updateConnectedDevices() {
        let deviceIDs = Set(links.values.filter(\.isEstablished).compactMap { $0.peer?.info.deviceID })
        if deviceIDs != connectedDeviceIDs { connectedDeviceIDs = deviceIDs }
        let devices = links.values
            .filter(\.isEstablished)
            .compactMap { link in
                link.peer.map { ReceiverConnectedDevice(name: $0.info.deviceName, platform: $0.platform == .android ? .android : .apple) }
            }
            .sorted { $0.name < $1.name }
        // Unchanged lists must not re-render every view watching the store.
        if devices != connectedDevices {
            connectedDevices = devices
            connectedDeviceNames = devices.map(\.name)
        }
    }

    private func fail(_ message: String) {
        lastErrorMessage = message
        state = .failed(message)
        record("v2.listener.failed", message: message)
    }

    // MARK: - Diagnostics

    private func record(_ name: String, message: String, peerName: String? = nil) {
        let connectionState: ConnectionState
        if let first = connectedDeviceNames.first {
            connectionState = .connected(first)
        } else if case .failed(let message) = state {
            connectionState = .failed(message)
        } else {
            connectionState = listener == nil ? .idle : .advertising
        }
        let diagnostics = CarrierDiagnostics(
            role: "receiver.v2",
            localPeerName: displayName,
            serviceType: Self.serviceType,
            connectionState: connectionState,
            discoveredPeers: [],
            connectedPeers: connectedDeviceNames,
            lastErrorMessage: lastErrorMessage
        )
        let event = CarrierDiagnosticEvent(
            name: name,
            message: message,
            peerName: peerName,
            connectionState: connectionState,
            connectedPeers: connectedDeviceNames
        )
        try? diagnosticLogStore?.append(event: event, diagnostics: diagnostics)
    }

    private static func resolveDeviceID(defaults: UserDefaults = .standard) -> String {
        if let existing = defaults.string(forKey: deviceIDDefaultsKey), !existing.isEmpty {
            return existing
        }
        let next = UUID().uuidString
        defaults.set(next, forKey: deviceIDDefaultsKey)
        return next
    }
}

private struct LocalIPv4Address: Comparable {
    let interfaceName: String
    let address: String

    static func < (lhs: LocalIPv4Address, rhs: LocalIPv4Address) -> Bool {
        if lhs.priority != rhs.priority {
            return lhs.priority < rhs.priority
        }
        if lhs.interfaceName != rhs.interfaceName {
            return lhs.interfaceName < rhs.interfaceName
        }
        return lhs.address < rhs.address
    }

    var isTunnel: Bool {
        interfaceName.hasPrefix("utun") || interfaceName.hasPrefix("ipsec") || interfaceName.hasPrefix("ppp")
    }

    private var priority: Int {
        if interfaceName == "en0" {
            return 0
        }
        if interfaceName.hasPrefix("en") {
            return 1
        }
        if interfaceName.hasPrefix("bridge") {
            return 2
        }
        if interfaceName.hasPrefix("utun") || interfaceName.hasPrefix("awdl") || interfaceName.hasPrefix("llw") {
            return 9
        }
        return 5
    }
}

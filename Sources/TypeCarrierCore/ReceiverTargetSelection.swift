import Foundation

/// Picks the one receiver future sends go to.
///
/// Until the person picks a receiver or sends in this session, the connected receiver they used
/// most recently is the target, so a more recently used one that connects later takes over (the
/// order connections finish in at launch is arbitrary). Receivers never used fall back to the
/// earliest connected. Once settled, new connections and reconnects never steal the target; when
/// it drops, the most recently used survivor takes over.
/// Selection changes affect future sends; callers retain each in-flight target separately.
public struct ReceiverTargetSelection: Equatable, Sendable {
    public private(set) var selectedID: String?
    /// The person picked a target or sent in this session.
    public private(set) var isSettled = false

    public init() {}

    public mutating func reconcile(connected: [CarrierPeer], lastUsed: [String: Date] = [:]) {
        let current = target(in: connected)
        if current != nil, isSettled { return }
        let receivers = connected.filter { $0.role == .receiver }
        guard let preferred = Self.mostRecentlyUsed(receivers, lastUsed: lastUsed) else {
            selectedID = nil
            return
        }
        if let current {
            if Self.usedAt(preferred, lastUsed) > Self.usedAt(current, lastUsed) {
                selectedID = preferred.id
            }
            return
        }
        selectedID = preferred.id
    }

    public mutating func select(_ peer: CarrierPeer) {
        guard peer.role == .receiver else { return }
        selectedID = peer.id
        isSettled = true
    }

    /// A send went to the current target: it is no longer replaced by a more recently used one.
    public mutating func markSent() {
        isSettled = true
    }

    public func target(in connected: [CarrierPeer]) -> CarrierPeer? {
        connected.first { $0.id == selectedID && $0.role == .receiver }
    }

    /// The most recently used receiver; ties (including never used) go to the earliest in the list.
    static func mostRecentlyUsed(_ receivers: [CarrierPeer], lastUsed: [String: Date]) -> CarrierPeer? {
        receivers.reduce(nil) { best, peer in
            guard let best else { return peer }
            return usedAt(peer, lastUsed) > usedAt(best, lastUsed) ? peer : best
        }
    }

    private static func usedAt(_ peer: CarrierPeer, _ lastUsed: [String: Date]) -> Date {
        lastUsed[peer.id] ?? .distantPast
    }
}

/// When each receiver was last picked or sent to, kept on this device across launches.
/// Keys are stable receiver IDs; only the most recent entries are kept.
public struct ReceiverUsageHistory {
    public static let defaultKey = "receiverLastUsedAt"
    static let maxEntries = 32

    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = ReceiverUsageHistory.defaultKey) {
        self.defaults = defaults
        self.key = key
    }

    public var lastUsed: [String: Date] {
        let stored = defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
        return stored.mapValues { Date(timeIntervalSince1970: $0) }
    }

    public func record(_ receiverID: String, at date: Date = Date()) {
        var stored = defaults.dictionary(forKey: key) as? [String: Double] ?? [:]
        stored[receiverID] = date.timeIntervalSince1970
        if stored.count > Self.maxEntries {
            stored = Dictionary(uniqueKeysWithValues: stored.sorted { $0.value > $1.value }.prefix(Self.maxEntries).map { ($0.key, $0.value) })
        }
        defaults.set(stored, forKey: key)
    }
}

/// Decides when a send asks which receiver it goes to, so text is not pasted (or Return pressed)
/// on the wrong computer. Only while at least two receivers are connected, and only when the
/// target was not confirmed recently: the first send after launch, after `idleInterval` without
/// sending or picking, after the target changed on its own, or after another receiver connected.
public struct SendTargetConfirmation: Equatable, Sendable {
    public let idleInterval: TimeInterval
    private var lastConfirmedAt: Date?
    private var confirmedTargetID: String?
    private var confirmedReceiverIDs: Set<String> = []

    public init(idleInterval: TimeInterval) {
        self.idleInterval = idleInterval
    }

    public init(idle: Duration = CarrierTiming.sendTargetConfirmationIdle) {
        idleInterval = Double(idle.components.seconds) + Double(idle.components.attoseconds) / 1e18
    }

    public func needsConfirmation(receiverIDs: [String], targetID: String, now: Date = Date()) -> Bool {
        let receivers = Set(receiverIDs)
        guard receivers.count >= 2 else { return false }
        guard let lastConfirmedAt, now.timeIntervalSince(lastConfirmedAt) < idleInterval else { return true }
        // The confirmed target itself connecting later (picked while it was still connecting) is no surprise.
        return targetID != confirmedTargetID || !receivers.subtracting([targetID]).isSubset(of: confirmedReceiverIDs)
    }

    /// The person sent to, or picked, `targetID` while `receiverIDs` were connected.
    public mutating func confirm(targetID: String, receiverIDs: [String], now: Date = Date()) {
        lastConfirmedAt = now
        confirmedTargetID = targetID
        confirmedReceiverIDs = Set(receiverIDs)
    }
}

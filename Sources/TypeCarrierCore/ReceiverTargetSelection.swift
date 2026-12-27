import Foundation

/// The person's order of receivers, first is preferred. Holds stable receiver IDs.
///
/// Only a manual pick changes the order between receivers: connecting, dropping and sending do
/// not. A pick says "this one rather than the others I could have picked", so it moves ahead of
/// the receivers connected at that moment only; one that was not connected keeps its place.
public struct ReceiverOrder: Equatable, Sendable {
    public private(set) var ids: [String]

    public init(_ ids: [String] = []) {
        self.ids = ids
    }

    /// Receivers seen for the first time go last, in the order given.
    public mutating func add(_ newIDs: [String]) {
        for id in newIDs where !ids.contains(id) { ids.append(id) }
    }

    public mutating func pick(_ id: String, over connectedIDs: [String]) {
        add([id])
        add(connectedIDs)
        guard let current = ids.firstIndex(of: id),
              let first = ids.firstIndex(where: { $0 != id && connectedIDs.contains($0) }),
              first < current else { return }
        ids.remove(at: current)
        ids.insert(id, at: first)
    }

    public mutating func remove(_ id: String) {
        ids.removeAll { $0 == id }
    }

    public func first(in connectedIDs: [String]) -> String? {
        ids.first(where: connectedIDs.contains) ?? connectedIDs.first
    }
}

/// Picks the one receiver future sends go to: always the first connected one in the person's order.
/// A receiver that drops is stood in for by the next one and is the target again once it is back.
/// Selection changes affect future sends; callers retain each in-flight target separately.
public struct ReceiverTargetSelection: Equatable, Sendable {
    public private(set) var order: ReceiverOrder
    public private(set) var selectedID: String?

    public init(order: ReceiverOrder = ReceiverOrder()) {
        self.order = order
    }

    public mutating func reconcile(connected: [CarrierPeer]) {
        let ids = Self.receiverIDs(connected)
        order.add(ids)
        selectedID = order.first(in: ids)
    }

    /// The person picked `peer` while `connected` were connected.
    public mutating func select(_ peer: CarrierPeer, connected: [CarrierPeer]) {
        guard peer.role == .receiver else { return }
        order.pick(peer.id, over: Self.receiverIDs(connected))
        selectedID = peer.id
    }

    /// The pairing was removed; paired again, it is a new receiver.
    public mutating func forget(_ receiverID: String) {
        order.remove(receiverID)
    }

    public func target(in connected: [CarrierPeer]) -> CarrierPeer? {
        connected.first { $0.id == selectedID && $0.role == .receiver }
    }

    private static func receiverIDs(_ peers: [CarrierPeer]) -> [String] {
        peers.filter { $0.role == .receiver }.map(\.id)
    }
}

/// Keeps the person's receiver order on this device across launches.
public struct ReceiverOrderStore {
    public static let defaultKey = "receiverOrder"
    /// Earlier versions kept when each receiver was last used; its order is the starting order.
    static let legacyLastUsedKey = "receiverLastUsedAt"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> ReceiverOrder {
        if let ids = defaults.stringArray(forKey: Self.defaultKey) { return ReceiverOrder(ids) }
        let lastUsed = defaults.dictionary(forKey: Self.legacyLastUsedKey) as? [String: Double] ?? [:]
        return ReceiverOrder(lastUsed.sorted { $0.value > $1.value }.map(\.key))
    }

    public func save(_ order: ReceiverOrder) {
        defaults.set(order.ids, forKey: Self.defaultKey)
        defaults.removeObject(forKey: Self.legacyLastUsedKey)
    }
}

/// Decides when a send asks which receiver it goes to, so text is not pasted (or Return pressed)
/// on the wrong computer. With at least two receivers connected, it asks when the target was not
/// confirmed recently: the first send after launch, after `idleInterval` without sending or
/// picking, when the target is not the confirmed one, or after another receiver connected. With
/// one connected it asks only when that is not the confirmed one: it may be standing in for it.
public struct SendTargetConfirmation: Equatable, Sendable {
    public enum Reason: String, Sendable {
        case firstSend, idle, targetChanged, newReceiver
    }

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

    /// Why this send should ask first, or nil when it can go.
    public func reasonToAsk(receiverIDs: [String], targetID: String, now: Date = Date()) -> Reason? {
        let receivers = Set(receiverIDs)
        guard let lastConfirmedAt else { return receivers.count >= 2 ? .firstSend : nil }
        if targetID != confirmedTargetID { return .targetChanged }
        guard receivers.count >= 2 else { return nil }
        if now.timeIntervalSince(lastConfirmedAt) >= idleInterval { return .idle }
        // The confirmed target itself connecting later (picked while it was still connecting) is no surprise.
        return receivers.subtracting([targetID]).isSubset(of: confirmedReceiverIDs) ? nil : .newReceiver
    }

    /// The person sent to, or picked, `targetID` while `receiverIDs` were connected.
    public mutating func confirm(targetID: String, receiverIDs: [String], now: Date = Date()) {
        lastConfirmedAt = now
        confirmedTargetID = targetID
        confirmedReceiverIDs = Set(receiverIDs)
    }
}

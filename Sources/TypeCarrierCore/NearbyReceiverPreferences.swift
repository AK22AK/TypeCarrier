import Foundation

/// What the person decided about computers seen nearby that this phone has not paired with, kept
/// on this device by stable receiver ID. Android mirrors it in `domain/NearbyReceivers.kt`.
///
/// - Acknowledged: no longer announced as new, but still listed and offered for pairing.
/// - Hidden: not listed, offered or announced anywhere until the person shows it again.
public struct NearbyReceiverPreferences {
    public struct HiddenReceiver: Identifiable, Equatable, Sendable {
        public let id: String
        /// The name when it was hidden, to list it while it is away.
        public let name: String
    }

    static let acknowledgedKey = "nearbyReceiversAcknowledged"
    static let hiddenKey = "nearbyReceiversHidden"
    static let maxAcknowledged = 128

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Oldest first; only the most recent entries are kept.
    private var acknowledged: [String] {
        defaults.stringArray(forKey: Self.acknowledgedKey) ?? []
    }

    private var hiddenNames: [String: String] {
        defaults.dictionary(forKey: Self.hiddenKey) as? [String: String] ?? [:]
    }

    public var hidden: [HiddenReceiver] {
        hiddenNames.map { HiddenReceiver(id: $0.key, name: $0.value) }
            .sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    public func visible(_ receivers: [CarrierV2DiscoveredReceiver]) -> [CarrierV2DiscoveredReceiver] {
        let hidden = hiddenNames
        return receivers.filter { hidden[$0.id] == nil }
    }

    /// Visible receivers the person has not been told about yet.
    public func new(in receivers: [CarrierV2DiscoveredReceiver]) -> [CarrierV2DiscoveredReceiver] {
        let known = Set(acknowledged)
        return visible(receivers).filter { !known.contains($0.id) }
    }

    /// Returns whether anything changed.
    @discardableResult
    public func acknowledge(_ ids: [String]) -> Bool {
        let stored = acknowledged
        let added = ids.filter { !stored.contains($0) }
        guard !added.isEmpty else { return false }
        defaults.set(Array((stored + added).suffix(Self.maxAcknowledged)), forKey: Self.acknowledgedKey)
        return true
    }

    public func hide(_ receiver: CarrierV2DiscoveredReceiver) {
        var names = hiddenNames
        names[receiver.id] = receiver.name
        defaults.set(names, forKey: Self.hiddenKey)
        acknowledge([receiver.id])
    }

    /// Shows a hidden receiver again. It stays acknowledged: the person just dealt with it.
    @discardableResult
    public func unhide(_ id: String) -> Bool {
        var names = hiddenNames
        guard names.removeValue(forKey: id) != nil else { return false }
        defaults.set(names, forKey: Self.hiddenKey)
        return true
    }

    /// A paired receiver is neither new nor hidden, also after its pairing is removed.
    @discardableResult
    public func receiversPaired(_ ids: [String]) -> Bool {
        let acknowledgedAny = acknowledge(ids)
        let unhidAny = ids.map { unhide($0) }.contains(true)
        return acknowledgedAny || unhidAny
    }
}

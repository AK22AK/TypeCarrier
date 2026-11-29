import Combine
import Foundation

/// Keeps a receiver that dropped on its own looking connected for a short grace, the same rule as
/// Android's silent repair: a quick reconnect goes unnoticed, a slower one shows "正在重新连接 X",
/// and only a failed one shows as not connected.
///
/// Feed it every connected/connecting snapshot. Call `reset()` when the person stops or restarts
/// the connection, since that drop is intended.
@MainActor
public final class SilentReconnectHold: ObservableObject {
    /// How long a dropped receiver keeps looking connected (Configs/timing.toml).
    public nonisolated static let defaultGrace: Duration = CarrierTiming.silentReconnectGrace

    /// Dropped receivers still inside the grace: shown as connected.
    @Published public private(set) var heldPeers: [CarrierPeer] = []
    /// Receivers whose reconnect outlasted the grace and has not finished.
    @Published public private(set) var reconnectingIDs: Set<String> = []

    private let grace: Duration
    private var previouslyConnected: [CarrierPeer] = []
    private var timers: [String: Task<Void, Never>] = [:]

    public init(grace: Duration = SilentReconnectHold.defaultGrace) {
        self.grace = grace
    }

    /// - Parameter intendedDisconnects: peer IDs the person disconnected; their drop is not held.
    public func update(connected: [CarrierPeer], intendedDisconnects: Set<String> = []) {
        let connectedIDs = Set(connected.map(\.id))
        for peer in previouslyConnected where !connectedIDs.contains(peer.id) && !intendedDisconnects.contains(peer.id) {
            hold(peer)
        }
        for id in connectedIDs {
            release(id)
            reconnectingIDs.remove(id)
        }
        for id in intendedDisconnects {
            release(id)
            reconnectingIDs.remove(id)
        }
        previouslyConnected = connected
    }

    /// Holds receivers that were lost while nobody was watching (the app was in the background or
    /// restarted its connection): they look connected through the grace like any other drop.
    public func hold(_ peers: [CarrierPeer]) {
        for peer in peers { hold(peer) }
    }

    public func reset() {
        timers.values.forEach { $0.cancel() }
        timers.removeAll()
        heldPeers.removeAll()
        reconnectingIDs.removeAll()
        previouslyConnected.removeAll()
    }

    private func hold(_ peer: CarrierPeer) {
        guard !heldPeers.contains(where: { $0.id == peer.id }) else { return }
        heldPeers.append(peer)
        let grace = grace
        timers[peer.id] = Task { @MainActor [weak self] in
            try? await Task.sleep(for: grace)
            guard !Task.isCancelled, let self else { return }
            self.release(peer.id)
            self.reconnectingIDs.insert(peer.id)
        }
    }

    private func release(_ id: String) {
        timers.removeValue(forKey: id)?.cancel()
        heldPeers.removeAll { $0.id == id }
    }
}

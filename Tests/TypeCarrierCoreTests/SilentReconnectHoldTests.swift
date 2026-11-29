import Testing
@testable import TypeCarrierCore

@MainActor
@Suite("SilentReconnectHold")
struct SilentReconnectHoldTests {
    private let mac = CarrierPeer(id: "mac", displayName: "Mac", role: .receiver)

    @Test("A dropped receiver stays held, then shows as reconnecting after the grace")
    func dropIsHeldThenReconnecting() async throws {
        let hold = SilentReconnectHold(grace: .milliseconds(50))
        hold.update(connected: [mac])
        hold.update(connected: [])

        #expect(hold.heldPeers == [mac])
        #expect(hold.reconnectingIDs.isEmpty)

        try await Task.sleep(for: .milliseconds(200))
        #expect(hold.heldPeers.isEmpty)
        #expect(hold.reconnectingIDs == ["mac"])
    }

    @Test("A quick reconnect ends the hold without ever showing reconnecting")
    func quickReconnectIsSilent() async throws {
        let hold = SilentReconnectHold(grace: .milliseconds(50))
        hold.update(connected: [mac])
        hold.update(connected: [])
        hold.update(connected: [mac])

        try await Task.sleep(for: .milliseconds(200))
        #expect(hold.heldPeers.isEmpty)
        #expect(hold.reconnectingIDs.isEmpty)
    }

    @Test("A disconnect the person asked for is not held")
    func intendedDisconnectIsNotHeld() {
        let hold = SilentReconnectHold(grace: .milliseconds(50))
        hold.update(connected: [mac])
        hold.update(connected: [], intendedDisconnects: ["mac"])

        #expect(hold.heldPeers.isEmpty)
    }

    @Test("Reset drops every hold")
    func resetClearsHolds() async throws {
        let hold = SilentReconnectHold(grace: .milliseconds(50))
        hold.update(connected: [mac])
        hold.update(connected: [])
        hold.reset()

        try await Task.sleep(for: .milliseconds(200))
        #expect(hold.heldPeers.isEmpty)
        #expect(hold.reconnectingIDs.isEmpty)
    }

    @Test("Receivers lost while nobody watched are held like a drop, and released on reconnect")
    func explicitHoldBehavesLikeADrop() async throws {
        let hold = SilentReconnectHold(grace: .milliseconds(50))
        hold.hold([mac, mac])
        #expect(hold.heldPeers == [mac])

        hold.update(connected: [mac])
        #expect(hold.heldPeers.isEmpty)
        try await Task.sleep(for: .milliseconds(200))
        #expect(hold.reconnectingIDs.isEmpty)
    }
}

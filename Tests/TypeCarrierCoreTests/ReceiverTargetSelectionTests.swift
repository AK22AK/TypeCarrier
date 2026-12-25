import XCTest
@testable import TypeCarrierCore

final class ReceiverTargetSelectionTests: XCTestCase {
    private let z = CarrierPeer(id: "Z", displayName: "Mac", role: .receiver)
    private let a = CarrierPeer(id: "A", displayName: "Mac", role: .receiver)
    private let b = CarrierPeer(id: "B", displayName: "Mac", role: .receiver)

    func testFirstConnectedWinsAndNewConnectionsDoNotStealSelection() {
        var selection = ReceiverTargetSelection()
        selection.reconcile(connected: [z])
        XCTAssertEqual(selection.selectedID, z.id)
        selection.reconcile(connected: [z, a])
        XCTAssertEqual(selection.selectedID, z.id)
        selection.select(a)
        selection.reconcile(connected: [z, a, b])
        XCTAssertEqual(selection.selectedID, a.id)
    }

    func testDisconnectFallsBackToEarliestSurvivorAndReconnectDoesNotSteal() {
        var selection = ReceiverTargetSelection()
        selection.reconcile(connected: [z, a, b])
        selection.select(b)
        selection.reconcile(connected: [z, a])
        XCTAssertEqual(selection.selectedID, z.id)
        selection.reconcile(connected: [a])
        XCTAssertEqual(selection.selectedID, a.id)
        selection.reconcile(connected: [a, b])
        XCTAssertEqual(selection.selectedID, a.id)
        selection.reconcile(connected: [a])
        XCTAssertEqual(selection.selectedID, a.id)
        selection.reconcile(connected: [])
        XCTAssertNil(selection.selectedID)
        selection.reconcile(connected: [z, a])
        XCTAssertEqual(selection.selectedID, z.id)
    }

    func testSelectionChangesDoNotMutateCapturedInFlightTarget() {
        var selection = ReceiverTargetSelection()
        selection.reconcile(connected: [a, b])
        let capturedTarget = selection.target(in: [a, b])
        selection.select(b)
        selection.reconcile(connected: [b])
        XCTAssertEqual(capturedTarget, a)
        XCTAssertEqual(selection.target(in: [b]), b)
    }

    func testNewSessionPrefersMostRecentlyUsedReceiver() {
        let lastUsed = [a.id: Date(timeIntervalSince1970: 200), z.id: Date(timeIntervalSince1970: 100)]
        var selection = ReceiverTargetSelection()
        selection.reconcile(connected: [z, a], lastUsed: lastUsed)
        XCTAssertEqual(selection.selectedID, a.id)
    }

    func testMoreRecentlyUsedLaterConnectionTakesOverUntilSettled() {
        let lastUsed = [a.id: Date(timeIntervalSince1970: 200), z.id: Date(timeIntervalSince1970: 100)]
        var selection = ReceiverTargetSelection()
        selection.reconcile(connected: [z], lastUsed: lastUsed)
        XCTAssertEqual(selection.selectedID, z.id)
        selection.reconcile(connected: [z, b], lastUsed: lastUsed)
        XCTAssertEqual(selection.selectedID, z.id, "never used receiver does not take over")
        selection.reconcile(connected: [z, b, a], lastUsed: lastUsed)
        XCTAssertEqual(selection.selectedID, a.id)
    }

    func testSendingSettlesTheTarget() {
        let lastUsed = [a.id: Date(timeIntervalSince1970: 200)]
        var selection = ReceiverTargetSelection()
        selection.reconcile(connected: [z], lastUsed: lastUsed)
        selection.markSent()
        selection.reconcile(connected: [z, a], lastUsed: lastUsed)
        XCTAssertEqual(selection.selectedID, z.id)
    }

    func testPickingSettlesTheTarget() {
        let lastUsed = [a.id: Date(timeIntervalSince1970: 200)]
        var selection = ReceiverTargetSelection()
        selection.reconcile(connected: [z, b], lastUsed: lastUsed)
        selection.select(b)
        selection.reconcile(connected: [z, b, a], lastUsed: lastUsed)
        XCTAssertEqual(selection.selectedID, b.id)
    }

    func testDroppedTargetFallsBackToMostRecentlyUsedSurvivor() {
        let lastUsed = [b.id: Date(timeIntervalSince1970: 200)]
        var selection = ReceiverTargetSelection()
        selection.reconcile(connected: [z, a, b], lastUsed: lastUsed)
        selection.select(a)
        selection.reconcile(connected: [z, b], lastUsed: lastUsed)
        XCTAssertEqual(selection.selectedID, b.id)
    }

    func testUsageHistoryPersistsAndKeepsMostRecentEntries() throws {
        let suite = "ReceiverUsageHistoryTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let history = ReceiverUsageHistory(defaults: defaults)
        for index in 0..<(ReceiverUsageHistory.maxEntries + 3) {
            history.record("mac-\(index)", at: Date(timeIntervalSince1970: Double(index)))
        }
        let reloaded = ReceiverUsageHistory(defaults: defaults).lastUsed
        XCTAssertEqual(reloaded.count, ReceiverUsageHistory.maxEntries)
        XCTAssertNil(reloaded["mac-0"])
        XCTAssertEqual(reloaded["mac-34"], Date(timeIntervalSince1970: 34))
    }

    func testOnlyReceiverCanBecomeTarget() {
        let sender = CarrierPeer(id: "sender", displayName: "Phone", role: .sender)
        var selection = ReceiverTargetSelection()
        selection.reconcile(connected: [sender, z])
        selection.select(sender)
        XCTAssertEqual(selection.selectedID, z.id)
        selection.reconcile(connected: [sender])
        XCTAssertNil(selection.selectedID)
    }
}

final class SendTargetConfirmationTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    func testSingleReceiverNeverAsks() {
        let confirmation = SendTargetConfirmation(idleInterval: 60)
        XCTAssertFalse(confirmation.needsConfirmation(receiverIDs: ["A"], targetID: "A", now: start))
    }

    func testFirstSendWithSeveralReceiversAsksThenNotAgainUntilIdle() {
        var confirmation = SendTargetConfirmation(idleInterval: 60)
        XCTAssertTrue(confirmation.needsConfirmation(receiverIDs: ["A", "B"], targetID: "A", now: start))
        confirmation.confirm(targetID: "A", receiverIDs: ["A", "B"], now: start)
        XCTAssertFalse(confirmation.needsConfirmation(receiverIDs: ["A", "B"], targetID: "A", now: start + 59))
        confirmation.confirm(targetID: "A", receiverIDs: ["A", "B"], now: start + 59)
        XCTAssertFalse(confirmation.needsConfirmation(receiverIDs: ["A", "B"], targetID: "A", now: start + 118))
        XCTAssertTrue(confirmation.needsConfirmation(receiverIDs: ["A", "B"], targetID: "A", now: start + 119))
    }

    func testTargetChangedOnItsOwnAsks() {
        var confirmation = SendTargetConfirmation(idleInterval: 60)
        confirmation.confirm(targetID: "A", receiverIDs: ["A", "B", "C"], now: start)
        XCTAssertTrue(confirmation.needsConfirmation(receiverIDs: ["B", "C"], targetID: "B", now: start + 1))
    }

    func testNewlyConnectedReceiverAsks() {
        var confirmation = SendTargetConfirmation(idleInterval: 60)
        confirmation.confirm(targetID: "A", receiverIDs: ["A"], now: start)
        XCTAssertTrue(confirmation.needsConfirmation(receiverIDs: ["A", "B"], targetID: "A", now: start + 1))
        confirmation.confirm(targetID: "A", receiverIDs: ["A", "B", "C"], now: start + 1)
        XCTAssertFalse(confirmation.needsConfirmation(receiverIDs: ["A", "C"], targetID: "A", now: start + 2))
    }

    func testPickedTargetConnectingLaterDoesNotAsk() {
        var confirmation = SendTargetConfirmation(idleInterval: 60)
        confirmation.confirm(targetID: "B", receiverIDs: ["A"], now: start)
        XCTAssertFalse(confirmation.needsConfirmation(receiverIDs: ["A", "B"], targetID: "B", now: start + 1))
    }
}

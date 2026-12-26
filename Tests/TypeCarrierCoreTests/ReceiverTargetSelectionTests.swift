import XCTest
@testable import TypeCarrierCore

final class ReceiverTargetSelectionTests: XCTestCase {
    private let a = CarrierPeer(id: "A", displayName: "Mac", role: .receiver)
    private let b = CarrierPeer(id: "B", displayName: "Mac", role: .receiver)
    private let c = CarrierPeer(id: "C", displayName: "Mac", role: .receiver)

    func testNewReceiversGoLastAndDoNotTakeTheTarget() {
        var selection = ReceiverTargetSelection()
        selection.reconcile(connected: [b])
        selection.reconcile(connected: [a, b])
        XCTAssertEqual(selection.order.ids, ["B", "A"])
        XCTAssertEqual(selection.selectedID, "B")
    }

    func testPickedReceiverIsTheTargetAgainAfterReconnectingLast() {
        var selection = ReceiverTargetSelection()
        selection.reconcile(connected: [a, b])
        selection.select(b, connected: [a, b])
        // The app went to the background: all drop, and the other one is back first.
        selection.reconcile(connected: [])
        XCTAssertNil(selection.selectedID)
        selection.reconcile(connected: [a])
        XCTAssertEqual(selection.selectedID, "A")
        selection.reconcile(connected: [a, b])
        XCTAssertEqual(selection.selectedID, "B")
        // It drops alone and comes back.
        selection.reconcile(connected: [a])
        selection.reconcile(connected: [a, b])
        XCTAssertEqual(selection.selectedID, "B")
    }

    func testPickMovesAheadOfConnectedReceiversOnly() {
        var selection = ReceiverTargetSelection(order: ReceiverOrder(["A", "B", "C"]))
        selection.select(c, connected: [b, c])
        XCTAssertEqual(selection.order.ids, ["A", "C", "B"])
        XCTAssertEqual(selection.selectedID, "C")
        selection.reconcile(connected: [a, b, c])
        XCTAssertEqual(selection.selectedID, "A")
        selection.select(c, connected: [a, b, c])
        XCTAssertEqual(selection.order.ids, ["C", "A", "B"])
    }

    func testPickingTheFirstConnectedReceiverChangesNothing() {
        var selection = ReceiverTargetSelection(order: ReceiverOrder(["A", "B", "C"]))
        selection.select(b, connected: [b, c])
        XCTAssertEqual(selection.order.ids, ["A", "B", "C"])
        selection.select(c, connected: [c])
        XCTAssertEqual(selection.order.ids, ["A", "B", "C"])
    }

    func testForgottenReceiverIsNewWhenPairedAgain() {
        var selection = ReceiverTargetSelection(order: ReceiverOrder(["A", "B"]))
        selection.forget("A")
        selection.reconcile(connected: [a, b])
        XCTAssertEqual(selection.order.ids, ["B", "A"])
        XCTAssertEqual(selection.selectedID, "B")
    }

    func testSelectionChangesDoNotMutateCapturedInFlightTarget() {
        var selection = ReceiverTargetSelection()
        selection.reconcile(connected: [a, b])
        let capturedTarget = selection.target(in: [a, b])
        selection.select(b, connected: [a, b])
        selection.reconcile(connected: [b])
        XCTAssertEqual(capturedTarget, a)
        XCTAssertEqual(selection.target(in: [b]), b)
    }

    func testOnlyReceiverCanBecomeTarget() {
        let sender = CarrierPeer(id: "sender", displayName: "Phone", role: .sender)
        var selection = ReceiverTargetSelection()
        selection.reconcile(connected: [sender, a])
        selection.select(sender, connected: [sender, a])
        XCTAssertEqual(selection.selectedID, "A")
        XCTAssertEqual(selection.order.ids, ["A"])
        selection.reconcile(connected: [sender])
        XCTAssertNil(selection.selectedID)
    }

    func testOrderPersistsAndStartsFromTheEarlierUsageTimes() throws {
        let suite = "ReceiverOrderStoreTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ReceiverOrderStore(defaults: defaults)
        XCTAssertEqual(store.load().ids, [])
        defaults.set(["A": 100.0, "B": 200.0], forKey: ReceiverOrderStore.legacyLastUsedKey)
        XCTAssertEqual(store.load().ids, ["B", "A"])
        store.save(ReceiverOrder(["A", "B"]))
        XCTAssertEqual(ReceiverOrderStore(defaults: defaults).load().ids, ["A", "B"])
    }
}

final class SendTargetConfirmationTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    func testSingleReceiverDoesNotAskOnTheFirstSend() {
        let confirmation = SendTargetConfirmation(idleInterval: 60)
        XCTAssertNil(confirmation.reasonToAsk(receiverIDs: ["A"], targetID: "A", now: start))
    }

    func testFirstSendWithSeveralReceiversAsksThenNotAgainUntilIdle() {
        var confirmation = SendTargetConfirmation(idleInterval: 60)
        XCTAssertEqual(confirmation.reasonToAsk(receiverIDs: ["A", "B"], targetID: "A", now: start), .firstSend)
        confirmation.confirm(targetID: "A", receiverIDs: ["A", "B"], now: start)
        XCTAssertNil(confirmation.reasonToAsk(receiverIDs: ["A", "B"], targetID: "A", now: start + 59))
        confirmation.confirm(targetID: "A", receiverIDs: ["A", "B"], now: start + 59)
        XCTAssertNil(confirmation.reasonToAsk(receiverIDs: ["A", "B"], targetID: "A", now: start + 118))
        XCTAssertEqual(confirmation.reasonToAsk(receiverIDs: ["A", "B"], targetID: "A", now: start + 119), .idle)
    }

    func testTargetChangedOnItsOwnAsks() {
        var confirmation = SendTargetConfirmation(idleInterval: 60)
        confirmation.confirm(targetID: "A", receiverIDs: ["A", "B", "C"], now: start)
        XCTAssertEqual(confirmation.reasonToAsk(receiverIDs: ["B", "C"], targetID: "B", now: start + 1), .targetChanged)
    }

    func testNewlyConnectedReceiverAsks() {
        var confirmation = SendTargetConfirmation(idleInterval: 60)
        confirmation.confirm(targetID: "A", receiverIDs: ["A"], now: start)
        XCTAssertEqual(confirmation.reasonToAsk(receiverIDs: ["A", "B"], targetID: "A", now: start + 1), .newReceiver)
        confirmation.confirm(targetID: "A", receiverIDs: ["A", "B", "C"], now: start + 1)
        XCTAssertNil(confirmation.reasonToAsk(receiverIDs: ["A", "C"], targetID: "A", now: start + 2))
    }

    func testPickedTargetConnectingLaterDoesNotAsk() {
        var confirmation = SendTargetConfirmation(idleInterval: 60)
        confirmation.confirm(targetID: "B", receiverIDs: ["A"], now: start)
        XCTAssertNil(confirmation.reasonToAsk(receiverIDs: ["A", "B"], targetID: "B", now: start + 1))
    }

    func testSingleReceiverStandingInForTheConfirmedOneAsks() {
        var confirmation = SendTargetConfirmation(idleInterval: 60)
        confirmation.confirm(targetID: "A", receiverIDs: ["A", "B"], now: start)
        XCTAssertEqual(confirmation.reasonToAsk(receiverIDs: ["B"], targetID: "B", now: start + 1), .targetChanged)
        XCTAssertNil(confirmation.reasonToAsk(receiverIDs: ["A"], targetID: "A", now: start + 120))
    }

    func testConfirmedTargetBackAfterADropDoesNotAsk() {
        var confirmation = SendTargetConfirmation(idleInterval: 60)
        confirmation.confirm(targetID: "A", receiverIDs: ["A", "B"], now: start)
        XCTAssertNil(confirmation.reasonToAsk(receiverIDs: ["B", "A"], targetID: "A", now: start + 10))
    }
}

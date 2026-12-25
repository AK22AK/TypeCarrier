import XCTest
@testable import TypeCarrierCore

final class ForegroundConnectionRecoveryTests: XCTestCase {
    func testInitialActivationDoesNotRequestRecoveryWithoutBackgroundHistory() {
        var recovery = ForegroundConnectionRecovery(backgroundDisconnectGraceSeconds: 12)

        let action = recovery.didBecomeActive(
            at: Date(timeIntervalSince1970: 100),
            hasStarted: true,
            isSending: false,
            isConnected: false
        )

        XCTAssertEqual(action, .none)
    }

    func testLongBackgroundActivationRequestsFreshRestart() {
        var recovery = ForegroundConnectionRecovery(backgroundDisconnectGraceSeconds: 12)
        recovery.didEnterBackground(at: Date(timeIntervalSince1970: 100))

        let action = recovery.didBecomeActive(
            at: Date(timeIntervalSince1970: 120),
            hasStarted: true,
            isSending: false,
            isConnected: false
        )

        XCTAssertEqual(
            action,
            .resumeFreshConnect(
                restartsExistingService: true,
                message: "Restarting after 20.0 seconds in background."
            )
        )
    }

    func testRecoveryRestartIdleDoesNotTriggerImmediateFreshRetry() {
        var recovery = ForegroundConnectionRecovery(backgroundDisconnectGraceSeconds: 12)
        recovery.beginResumeRecovery(restartsExistingService: true, keepsRetryBudget: false)

        let restartIdleAction = recovery.didChangeConnectionState(
            isConnected: false,
            isIdleOrFailed: true,
            displayText: "Idle"
        )
        XCTAssertEqual(restartIdleAction, .none)

        let realFailureAction = recovery.didChangeConnectionState(
            isConnected: false,
            isIdleOrFailed: true,
            displayText: "Idle"
        )
        XCTAssertEqual(
            realFailureAction,
            .resumeFreshRetry(message: "Restarting once after resume recovery reached Idle.")
        )
    }

    /// The 2026-12-13 log: a recovery left open by an early connect retried on the planned
    /// background disconnect and dialed from a locked phone.
    func testBackgroundDisconnectEndsOpenRecoveryWithoutRetry() {
        var recovery = ForegroundConnectionRecovery(backgroundDisconnectGraceSeconds: 12)
        recovery.beginResumeRecovery(restartsExistingService: false, keepsRetryBudget: false)
        recovery.didEnterBackground(at: Date(timeIntervalSince1970: 100))
        recovery.didDisconnectAfterBackgroundGrace()

        let action = recovery.didChangeConnectionState(
            isConnected: false,
            isIdleOrFailed: true,
            displayText: "Idle"
        )
        XCTAssertEqual(action, .none)
    }

    func testRecoveryDoesNotRetryWhileInBackground() {
        var recovery = ForegroundConnectionRecovery(backgroundDisconnectGraceSeconds: 12)
        recovery.beginResumeRecovery(restartsExistingService: false, keepsRetryBudget: false)
        recovery.didEnterBackground(at: Date(timeIntervalSince1970: 100))

        let action = recovery.didChangeConnectionState(
            isConnected: false,
            isIdleOrFailed: true,
            displayText: "Idle"
        )
        XCTAssertEqual(action, .none)
    }

    func testFreshConnectAfterBackgroundDisconnectStillRetriesOnce() {
        var recovery = ForegroundConnectionRecovery(backgroundDisconnectGraceSeconds: 12)
        recovery.didEnterBackground(at: Date(timeIntervalSince1970: 100))
        recovery.didDisconnectAfterBackgroundGrace()

        let activeAction = recovery.didBecomeActive(
            at: Date(timeIntervalSince1970: 200),
            hasStarted: false,
            isSending: false,
            isConnected: false
        )
        XCTAssertEqual(
            activeAction,
            .resumeFreshConnect(restartsExistingService: false, message: "Restarting after background disconnect.")
        )
        recovery.beginResumeRecovery(restartsExistingService: false, keepsRetryBudget: false)

        let failureAction = recovery.didChangeConnectionState(
            isConnected: false,
            isIdleOrFailed: true,
            displayText: "Idle"
        )
        XCTAssertEqual(
            failureAction,
            .resumeFreshRetry(message: "Restarting once after resume recovery reached Idle.")
        )
    }
}

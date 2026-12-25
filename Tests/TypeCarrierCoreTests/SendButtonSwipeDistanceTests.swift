import XCTest
@testable import TypeCarrierCore

final class SendButtonSwipeDistanceTests: XCTestCase {
    func testProgressIsEmptyWithinTapSlopAndFullAtReturnReady() {
        XCTAssertEqual(SendButtonSwipeDistance.progress(forDown: -20), 0)
        XCTAssertEqual(SendButtonSwipeDistance.progress(forDown: SendButtonSwipeDistance.tapSlop), 0)
        XCTAssertEqual(SendButtonSwipeDistance.progress(forDown: 30), 0.5, accuracy: 0.0001)
        XCTAssertEqual(SendButtonSwipeDistance.progress(forDown: SendButtonSwipeDistance.returnReady), 1)
        XCTAssertEqual(SendButtonSwipeDistance.progress(forDown: 300), 1)
    }

    func testLeavingReadyNeedsTheFingerAboveTheReadyLine() {
        XCTAssertLessThan(SendButtonSwipeDistance.leaveReady, SendButtonSwipeDistance.returnReady)
        XCTAssertGreaterThan(SendButtonSwipeDistance.leaveReady, SendButtonSwipeDistance.tapSlop)
    }

    func testGestureRawValuesStayStable() {
        // Persisted in UserDefaults; renaming a case would reset people's choice.
        XCTAssertEqual(SendWithReturnGesture.longPress.rawValue, "longPress")
        XCTAssertEqual(SendWithReturnGesture.swipeDown.rawValue, "swipeDown")
    }
}

import XCTest
@testable import TypeCarrierCore

final class AppAppearanceTests: XCTestCase {
    func testUnsetOrUnknownValueFollowsTheSystem() {
        XCTAssertEqual(AppAppearance(storedValue: nil), .system)
        XCTAssertEqual(AppAppearance(storedValue: "sepia"), .system)
    }

    func testEveryChoiceSurvivesStorage() {
        for appearance in AppAppearance.allCases {
            XCTAssertEqual(AppAppearance(storedValue: appearance.rawValue), appearance)
        }
    }
}

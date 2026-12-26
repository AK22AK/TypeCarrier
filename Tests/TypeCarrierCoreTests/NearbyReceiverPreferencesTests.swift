import Foundation
import XCTest
@testable import TypeCarrierCore

final class NearbyReceiverPreferencesTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "NearbyReceiverPreferencesTests"
    private let a = CarrierV2DiscoveredReceiver(id: "a", name: "A")
    private let b = CarrierV2DiscoveredReceiver(id: "b", name: "B")

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    func testAcknowledgedReceiverStaysVisibleButIsNoLongerNew() {
        let preferences = NearbyReceiverPreferences(defaults: defaults)
        XCTAssertEqual(preferences.new(in: [a, b]), [a, b])

        XCTAssertTrue(preferences.acknowledge(["a"]))
        XCTAssertFalse(preferences.acknowledge(["a"]))

        let reloaded = NearbyReceiverPreferences(defaults: defaults)
        XCTAssertEqual(reloaded.new(in: [a, b]), [b])
        XCTAssertEqual(reloaded.visible([a, b]), [a, b])
    }

    func testHiddenReceiverIsNotListedUntilShownAgain() {
        let preferences = NearbyReceiverPreferences(defaults: defaults)
        preferences.hide(a)
        XCTAssertEqual(preferences.visible([a, b]), [b])
        XCTAssertEqual(preferences.new(in: [a, b]), [b])
        XCTAssertEqual(preferences.hidden.map(\.name), ["A"])

        XCTAssertTrue(preferences.unhide("a"))
        XCTAssertEqual(preferences.visible([a, b]), [a, b])
        XCTAssertEqual(preferences.new(in: [a]), [])
    }

    func testPairedReceiverIsNeitherHiddenNorNewAfterItsPairingIsRemoved() {
        let preferences = NearbyReceiverPreferences(defaults: defaults)
        preferences.hide(a)
        XCTAssertTrue(preferences.receiversPaired(["a"]))
        XCTAssertFalse(preferences.receiversPaired(["a"]))
        XCTAssertEqual(preferences.visible([a]), [a])
        XCTAssertEqual(preferences.new(in: [a]), [])
    }

    func testOnlyRecentAcknowledgementsAreKept() {
        let preferences = NearbyReceiverPreferences(defaults: defaults)
        preferences.acknowledge(["a"])
        preferences.acknowledge((0..<NearbyReceiverPreferences.maxAcknowledged).map { "x\($0)" })
        XCTAssertEqual(preferences.new(in: [a]), [a])
    }
}

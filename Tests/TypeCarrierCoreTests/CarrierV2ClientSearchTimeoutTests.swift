import Foundation
import XCTest
@testable import TypeCarrierCore

@MainActor
final class CarrierV2ClientSearchTimeoutTests: XCTestCase {
    private var defaultsSuiteName: String!

    override func setUp() async throws {
        defaultsSuiteName = "CarrierV2ClientSearchTimeoutTests.\(UUID().uuidString)"
    }

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: defaultsSuiteName)
    }

    private func makeClient(timeout: Duration = .milliseconds(150)) -> CarrierV2Client {
        CarrierV2Client(
            displayName: "Test iPhone",
            deviceID: "test-phone",
            trustStore: CarrierV2TrustStore(storage: CarrierV2MemoryStorage()),
            defaults: UserDefaults(suiteName: defaultsSuiteName)!,
            searchTimeout: timeout
        )
    }

    private func wait(_ duration: Duration) async {
        try? await Task.sleep(for: duration)
    }

    func testDisconnectedReceiverIsRememberedUntilReconnectOrUnpair() {
        let client = makeClient()
        client.disconnect(deviceID: "mac-1")
        XCTAssertEqual(client.disconnectedReceiverIDs, ["mac-1"])

        // A relaunch still remembers it.
        XCTAssertEqual(makeClient().disconnectedReceiverIDs, ["mac-1"])

        client.reconnect(deviceID: "mac-1")
        XCTAssertEqual(client.disconnectedReceiverIDs, [])
        XCTAssertEqual(makeClient().disconnectedReceiverIDs, [])

        client.disconnect(deviceID: "mac-2")
        client.unpair(deviceID: "mac-2")
        XCTAssertEqual(makeClient().disconnectedReceiverIDs, [])
    }

    func testCachedAddressThatDoesNotAnswerIsForgotten() async throws {
        let defaults = UserDefaults(suiteName: defaultsSuiteName)!
        let trustStore = CarrierV2TrustStore(storage: CarrierV2MemoryStorage())
        try trustStore.pair(CarrierV2PairedDevice(
            deviceID: "mac-1", deviceName: "Mac", platform: .macOS,
            publicKey: Data(repeating: 1, count: 32), lastConnectedAt: Date()
        ))
        // Reserved for documentation (RFC 5737). A local proxy may still answer, so the timeout
        // is over before any answer can come.
        defaults.set(["mac-1": "192.0.2.1:17642"], forKey: CarrierV2Client.endpointCacheKey)
        let client = CarrierV2Client(displayName: "Test iPhone", deviceID: "test-phone", trustStore: trustStore, defaults: defaults, cachedEndpointTimeout: .zero)
        client.start()

        await wait(.milliseconds(300))

        XCTAssertNil((defaults.dictionary(forKey: CarrierV2Client.endpointCacheKey) as? [String: String])?["mac-1"])
        client.stop()
    }

    func testUnpairingReportsTheReceiver() {
        let client = makeClient()
        var unpaired: [String] = []
        let subscription = client.unpairedReceiverIDs.sink { unpaired.append($0) }
        client.unpair(deviceID: "mac-1")
        XCTAssertEqual(unpaired, ["mac-1"])
        subscription.cancel()
    }

    func testSearchStopsAfterTimeoutWithNothingConnected() async {
        let client = makeClient()
        client.start()
        XCTAssertEqual(client.connectionState, .searching)

        await wait(.milliseconds(500))

        XCTAssertTrue(client.searchTimedOut)
        XCTAssertEqual(client.connectionState, .failed(CarrierV2Client.searchTimedOutMessage))
        client.stop()
    }

    func testRetrySearchStartsAFreshBoundedSearch() async {
        let client = makeClient()
        client.start()
        await wait(.milliseconds(500))
        XCTAssertTrue(client.searchTimedOut)

        client.retrySearch()
        XCTAssertFalse(client.searchTimedOut)
        XCTAssertEqual(client.connectionState, .searching)

        await wait(.milliseconds(500))
        XCTAssertTrue(client.searchTimedOut)
        client.stop()
    }

    func testSearchHoldKeepsSearchingAndRestartsATimedOutSearch() async {
        let client = makeClient()
        client.start()
        await wait(.milliseconds(500))
        XCTAssertTrue(client.searchTimedOut)

        client.beginSearchHold()
        XCTAssertFalse(client.searchTimedOut)
        XCTAssertEqual(client.connectionState, .searching)
        await wait(.milliseconds(500))
        XCTAssertFalse(client.searchTimedOut, "The Mac list keeps the search alive while it is open.")

        client.endSearchHold()
        await wait(.milliseconds(500))
        XCTAssertTrue(client.searchTimedOut)
        client.stop()
    }

    func testStopClearsTimedOutStateAndStartSearchesAgain() async {
        let client = makeClient()
        client.start()
        await wait(.milliseconds(500))
        XCTAssertTrue(client.searchTimedOut)

        client.stop()
        XCTAssertFalse(client.searchTimedOut)
        XCTAssertEqual(client.connectionState, .idle)

        client.start()
        XCTAssertEqual(client.connectionState, .searching)
        client.stop()
    }

    func testSuspendedSearchNeverTimesOutAndResumeStartsAFreshSearch() async {
        let client = makeClient()
        client.start()
        client.suspendSearch()

        await wait(.milliseconds(500))
        XCTAssertFalse(client.searchTimedOut)

        client.resumeSearch()
        XCTAssertEqual(client.connectionState, .searching)
        await wait(.milliseconds(500))
        XCTAssertTrue(client.searchTimedOut)
        client.stop()
    }

    func testReconnectBackoffAndBackgroundGraceComeFromSharedTiming() {
        XCTAssertEqual(CarrierV2Client.retryDelays, [.milliseconds(300), .seconds(1), .seconds(2), .seconds(4)])
        XCTAssertEqual(ForegroundConnectionRecovery.defaultBackgroundDisconnectGraceSeconds, 12)
        XCTAssertEqual(CarrierTiming.staleConnection, .seconds(15))
    }

    func testReconnectSilentSessionsLeavesAClientWithoutSessionsAlone() {
        let client = makeClient()
        client.start()
        XCTAssertEqual(client.reconnectSilentSessions(), 0)
        XCTAssertEqual(client.connectionState, .searching)
        client.stop()
    }
}

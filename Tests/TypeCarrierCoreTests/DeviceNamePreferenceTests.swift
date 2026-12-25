import XCTest
@testable import TypeCarrierCore

final class DeviceNamePreferenceTests: XCTestCase {
    func testSystemNamePrefillAndWhitespaceEditsCannotCreateAnOverride() {
        var editor = DeviceNameEditState()
        editor.begin(effectiveName: "System Mac", hasCustomName: false)
        XCTAssertEqual(editor.draft, "System Mac")
        XCTAssertFalse(editor.canSave)
        editor.draft = "  System Mac \n"
        XCTAssertFalse(editor.canSave)
        XCTAssertNil(editor.savedName())
        editor.draft = " \n "
        XCTAssertFalse(editor.canSave)
        XCTAssertNil(editor.savedName())
    }

    func testChangedSaveTrimsAndBlankCustomSaveClearsExplicitly() {
        var editor = DeviceNameEditState()
        editor.begin(effectiveName: "Old", hasCustomName: true)
        editor.draft = " New "
        XCTAssertEqual(editor.savedName(), "New")
        XCTAssertFalse(editor.isEditing)
        editor.begin(effectiveName: "System Mac", hasCustomName: true)
        XCTAssertFalse(editor.canSave, "A custom name matching the system text keeps its source")
        editor.draft = " \n "
        XCTAssertEqual(editor.savedName(), "")
        XCTAssertFalse(editor.isEditing)
    }

    func testCancelAndReentryDiscardUnsavedDraft() {
        var editor = DeviceNameEditState()
        editor.begin(effectiveName: "Saved", hasCustomName: true)
        editor.draft = "Unsaved"
        editor.cancel()
        XCTAssertFalse(editor.isEditing)
        XCTAssertEqual(editor.draft, "")
        XCTAssertNil(editor.savedName())
        editor.begin(effectiveName: "Saved", hasCustomName: true)
        XCTAssertEqual(editor.draft, "Saved")
        XCTAssertFalse(editor.canSave)
    }

    func testSystemSelectionStaysPendingUntilSaveAndCancelDropsIt() {
        var editor = DeviceNameEditState()
        editor.begin(effectiveName: "Custom", hasCustomName: true)
        editor.selectSystemName("System Mac")
        XCTAssertTrue(editor.isEditing)
        XCTAssertEqual(editor.draft, "System Mac")
        XCTAssertEqual(editor.pendingSource, .system)
        XCTAssertTrue(editor.canSave)
        editor.cancel()
        XCTAssertNil(editor.savedName())
        editor.begin(effectiveName: "Custom", hasCustomName: true)
        XCTAssertEqual(editor.draft, "Custom")
        XCTAssertEqual(editor.pendingSource, .custom)
    }

    func testSameTextDifferentSourceCanSaveAndClearsOverride() {
        var editor = DeviceNameEditState()
        editor.begin(effectiveName: "System Mac", hasCustomName: true)
        editor.selectSystemName("System Mac")
        XCTAssertTrue(editor.canSave)
        XCTAssertEqual(editor.savedName(), "")
        editor.begin(effectiveName: "System Mac", hasCustomName: false)
        editor.selectSystemName("System Mac")
        XCTAssertFalse(editor.canSave)
    }

    func testEditingAfterSystemChoiceUsesFinalNormalizedText() {
        var editor = DeviceNameEditState()
        editor.begin(effectiveName: "Custom", hasCustomName: true)
        editor.selectSystemName("System")
        editor.draft = "  New Name  "
        XCTAssertEqual(editor.pendingSource, .custom)
        XCTAssertEqual(editor.savedName(), "New Name")
        editor.begin(effectiveName: "Custom", hasCustomName: true)
        editor.selectSystemName("System")
        editor.draft = "Other"
        editor.draft = " System "
        XCTAssertEqual(editor.pendingSource, .system)
        XCTAssertEqual(editor.savedName(), "")
    }

    func testTrimPersistenceAndResetLeaveOtherPreferencesUntouched() throws {
        let suite = "DeviceNameTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("stable-test-device", forKey: "identity")
        defaults.set("test-pairing-value", forKey: "pairing")
        let preference = DeviceNamePreference(defaults: defaults, key: "name")
        XCTAssertEqual(preference.save("  书房 Mac \n"), "书房 Mac")
        XCTAssertEqual(DeviceNamePreference(defaults: defaults, key: "name").customName, "书房 Mac")
        let longName = String(repeating: "完整名称🙂", count: 50)
        preference.save(longName)
        XCTAssertEqual(preference.customName, CarrierDeviceIdentity.limitedDisplayName(longName))
        XCTAssertTrue(longName.hasPrefix(preference.customName))
        XCTAssertLessThanOrEqual(preference.customName.utf8.count, 63)
        preference.save(" \n ")
        XCTAssertNil(defaults.object(forKey: "name"))
        XCTAssertEqual(defaults.string(forKey: "identity"), "stable-test-device")
        XCTAssertEqual(defaults.string(forKey: "pairing"), "test-pairing-value")
    }

    func testSystemFallbackAndMacFallbackAreResolvedFromCurrentValues() {
        XCTAssertEqual(CarrierDeviceIdentity.preferredDisplayName(customName: "  ", systemName: " New Mac ", fallbackName: "TypeCarrier Mac"), "New Mac")
        XCTAssertEqual(CarrierDeviceIdentity.preferredDisplayName(customName: nil, systemName: " ", fallbackName: "TypeCarrier Mac"), "TypeCarrier Mac")
        XCTAssertEqual(CarrierDeviceIdentity.preferredDisplayName(customName: " Work ", systemName: "System"), "Work")
    }

    func testTransportAliasIsNonemptyAndDoesNotSplitUnicodeCharacters() {
        for name in ["", String(repeating: "书房🙂", count: 30), String(repeating: "👨‍👩‍👧‍👦", count: 8)] {
            let alias = CarrierDeviceIdentity.serviceInstanceName(name)
            XCTAssertFalse(alias.isEmpty)
            XCTAssertLessThanOrEqual(alias.utf8.count, 63)
            XCTAssertTrue(name.isEmpty || name.hasPrefix(alias))
        }
    }

    func testNamesAreHeldToSixtyThreeBytesWithoutSplittingCharacters() {
        let long = String(repeating: "书", count: 30)
        XCTAssertTrue(CarrierDeviceIdentity.exceedsDisplayNameLimit(long))
        XCTAssertEqual(CarrierDeviceIdentity.preferredDisplayName(customName: nil, systemName: long), String(repeating: "书", count: 21))
        XCTAssertEqual(CarrierDeviceIdentity.preferredDisplayName(customName: long + "x", systemName: "Mac"), String(repeating: "书", count: 21))
        XCTAssertFalse(CarrierDeviceIdentity.exceedsDisplayNameLimit(String(repeating: "a", count: 63)))
        XCTAssertEqual(CarrierDeviceIdentity.limitedDisplayName(String(repeating: "a", count: 62) + "书"), String(repeating: "a", count: 62))
    }

    func testStoredAndTypedNamesStayWithinTheLimit() {
        let defaults = UserDefaults(suiteName: "name-limit-\(UUID().uuidString)")!
        let preference = DeviceNamePreference(defaults: defaults, key: "name")
        XCTAssertEqual(preference.save(String(repeating: "a", count: 80)), String(repeating: "a", count: 63))
        defaults.set(String(repeating: "b", count: 80), forKey: "name")
        XCTAssertEqual(preference.customName, String(repeating: "b", count: 63))

        var editor = DeviceNameEditState()
        editor.begin(effectiveName: "Mac", hasCustomName: false)
        editor.draft = String(repeating: "书", count: 25)
        XCTAssertEqual(editor.draft, String(repeating: "书", count: 21))
    }

    func testPickingALongSystemNameStillCountsAsTheSystemName() {
        let system = String(repeating: "书", count: 25)
        var editor = DeviceNameEditState()
        editor.begin(effectiveName: "Work", hasCustomName: true)
        editor.selectSystemName(system)
        XCTAssertEqual(editor.pendingSource, .system)
        XCTAssertEqual(editor.savedName(), "")
    }

    func testTwoLineNameKeepsTheStartAndTheEnd() {
        // One "unit" per character; a line holds 10.
        let one: (String) -> Bool = { $0.count <= 10 }
        let two: (String) -> Bool = { $0.count <= 20 }
        XCTAssertEqual(CarrierDeviceIdentity.twoLineHeadAndTail("short name", fitsTwoLines: two, fitsOneLine: one), "short name")
        let name = "abcdefghij-middle-part-0123456789"
        XCTAssertEqual(CarrierDeviceIdentity.twoLineHeadAndTail(name, fitsTwoLines: two, fitsOneLine: one), "abcdefghij\n… 23456789")
        XCTAssertEqual(CarrierDeviceIdentity.twoLineHeadAndTail("Design Team Room MacBook Pro debug", fitsTwoLines: two, fitsOneLine: one), "Design\n… debug")
    }
}

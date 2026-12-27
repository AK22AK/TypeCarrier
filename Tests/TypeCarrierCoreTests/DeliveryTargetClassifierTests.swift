import XCTest
@testable import TypeCarrierCore

final class DeliveryTargetClassifierTests: XCTestCase {
    private func state(_ facts: DeliveryTargetFacts) -> DeliveryTarget.State {
        DeliveryTargetClassifier.state(for: facts)
    }

    func testLockedScreenWinsOverEverything() {
        XCTAssertEqual(state(.init(screenLocked: true, role: "AXTextArea")), .locked)
    }

    func testPasswordFieldsAndSecureInputAreSecure() {
        XCTAssertEqual(state(.init(role: "AXTextField", subrole: "AXSecureTextField")), .secureField)
        XCTAssertEqual(state(.init(secureInput: true, role: "AXTextArea")), .secureField)
    }

    func testTextRolesAreEditable() {
        for role in ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"] {
            XCTAssertEqual(state(.init(role: role)), .editable, role)
        }
    }

    func testChromiumRichEditorIsEditableThroughItsEditableAncestor() {
        XCTAssertEqual(state(.init(engine: .chromium, role: "AXGroup", hasEditableAncestor: true)), .editable)
    }

    func testChromiumPageAreaWithoutEditableAncestorIsNotEditable() {
        XCTAssertEqual(state(.init(engine: .chromium, role: "AXGroup", hasSelectedTextRange: true)), .notEditable)
    }

    func testOpaqueNativeRolesAreUnknown() {
        XCTAssertEqual(state(.init(role: "AXGroup")), .unknown)
        XCTAssertEqual(state(.init(role: "AXScrollArea")), .unknown)
    }

    func testPageAreasOfAWebViewAreNotEditable() {
        XCTAssertEqual(state(.init(role: "AXWebArea", isInWebContent: true)), .notEditable)
        XCTAssertEqual(state(.init(role: "AXGroup", isInWebContent: true)), .notEditable)
    }

    func testPageEditableAsAWholeIsEditable() {
        XCTAssertEqual(state(.init(role: "AXWebArea", valueSettable: true, isInWebContent: true)), .editable)
    }

    func testDeliveredAppIsNamedUnlessLockedOrNotReported() {
        func app(_ state: DeliveryTarget.State, _ name: String? = "微信") -> String? {
            DeliveryTarget(state: state, appName: name, bundleIdentifier: nil).deliveredAppName
        }
        XCTAssertEqual(app(.editable), "微信")
        XCTAssertEqual(app(.unknown), "微信")
        XCTAssertEqual(app(.notEditable), "微信")
        XCTAssertEqual(app(.secureField), "微信")
        XCTAssertNil(app(.locked))
        XCTAssertNil(app(.unknown, nil))
        XCTAssertNil(app(.unknown, ""))
    }

    func testUnreadableFocusIsUnknown() {
        XCTAssertEqual(state(.init(engine: .chromium)), .unknown)
    }

    func testFocusOnlyOnTheWindowIsUnknown() {
        // Zed and Qt apps (PixPin) report only the window while their text areas take typing.
        XCTAssertEqual(state(.init(role: "AXWindow", subrole: "AXStandardWindow")), .unknown)
        XCTAssertEqual(state(.init(role: "AXWindow", subrole: "AXDialog")), .unknown)
        XCTAssertEqual(state(.init(engine: .chromium, role: "AXWindow")), .unknown)
    }

    func testListsButtonsAndLinksAreNotEditable() {
        for role in ["AXOutline", "AXButton", "AXList", "AXLink"] {
            XCTAssertEqual(state(.init(role: role)), .notEditable, role)
        }
    }

    func testSettableValueWithSelectionIsEditable() {
        XCTAssertEqual(state(.init(role: "AXGroup", valueSettable: true, hasSelectedTextRange: true)), .editable)
    }
}

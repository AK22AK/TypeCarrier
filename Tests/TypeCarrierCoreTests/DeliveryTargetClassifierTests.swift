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
        XCTAssertEqual(state(.init(role: "AXWebArea")), .unknown)
    }

    func testUnreadableFocusIsUnknown() {
        XCTAssertEqual(state(.init(engine: .chromium)), .unknown)
    }

    func testListsButtonsAndWindowsAreNotEditable() {
        for role in ["AXOutline", "AXButton", "AXWindow", "AXList"] {
            XCTAssertEqual(state(.init(role: role)), .notEditable, role)
        }
    }

    func testSettableValueWithSelectionIsEditable() {
        XCTAssertEqual(state(.init(role: "AXGroup", valueSettable: true, hasSelectedTextRange: true)), .editable)
    }
}

import XCTest
@testable import TypeCarrierCore

final class EditorRecordLoadTests: XCTestCase {
    private let draft = CarrierRecord(kind: .draft, status: .draft, text: "草稿")
    private let sent = CarrierRecord(kind: .outgoing, status: .received, text: "发过的")

    func testAsksWheneverTheEditorHasOtherText() {
        XCTAssertTrue(EditorRecordLoad.asksFirst(editorText: "写的", loading: "发过的", isSending: false))
        XCTAssertFalse(EditorRecordLoad.asksFirst(editorText: "", loading: "发过的", isSending: false))
        XCTAssertFalse(EditorRecordLoad.asksFirst(editorText: " \n", loading: "发过的", isSending: false))
        XCTAssertFalse(EditorRecordLoad.asksFirst(editorText: "发过的", loading: "发过的", isSending: false))
        XCTAssertFalse(EditorRecordLoad.asksFirst(editorText: "写的", loading: "发过的", isSending: true))
    }

    func testAnUntouchedDraftGoesBackAsItWas() {
        XCTAssertEqual(EditorRecordLoad.draft(editorText: "草稿", origin: draft), draft)
        for (text, origin) in [("草稿改过", draft), ("发过的", sent), ("新写的", nil)] {
            let saved = EditorRecordLoad.draft(editorText: text, origin: origin)
            XCTAssertEqual(saved.text, text)
            XCTAssertEqual(saved.kind, .draft)
            XCTAssertNotEqual(saved.id, origin?.id)
        }
    }

    func testAppendingStartsANewLine() {
        XCTAssertEqual(EditorRecordLoad.appending("二", to: "一"), "一\n二")
        XCTAssertEqual(EditorRecordLoad.appending("二", to: "一\n"), "一\n二")
        XCTAssertEqual(EditorRecordLoad.appending("二", to: ""), "二")
    }
}

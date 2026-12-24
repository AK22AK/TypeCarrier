import XCTest
@testable import TypeCarrierCore

/// Same cases as Android's RecordSearchTest.
final class RecordSearchTests: XCTestCase {
    func testBlankQueryMatchesEverything() {
        XCTAssertTrue(RecordSearch(" \n\u{3000}").matches("任意文字"))
    }

    func testIgnoresCase() {
        XCTAssertTrue(RecordSearch("hello").matches("Say HELLO"))
        XCTAssertTrue(RecordSearch("HELLO").matches("say hello"))
    }

    func testIgnoresFullAndHalfWidth() {
        XCTAssertTrue(RecordSearch("abc123").matches("ＡＢＣ１２３"))
        XCTAssertTrue(RecordSearch("ＡＢＣ").matches("abc"))
    }

    func testTrimsAndRequiresEveryTermInAnyOrder() {
        XCTAssertTrue(RecordSearch("  会议 ").matches("明天的会议"))
        XCTAssertTrue(RecordSearch("明天　会议").matches("会议改到明天"))
        XCTAssertFalse(RecordSearch("明天 会议").matches("会议取消"))
    }

    func testFindsTextPastTheFirstLines() {
        XCTAssertTrue(RecordSearch("末尾").matches("一\n二\n三\n四\n末尾"))
    }

    func testTreatsSymbolsLiterally() {
        XCTAssertFalse(RecordSearch("a.c").matches("abc"))
        XCTAssertTrue(RecordSearch("100%").matches("进度 100%"))
    }

    func testMatchesPartOfAnEmojiSequence() {
        XCTAssertTrue(RecordSearch("👨").matches("👨‍👩‍👧"))
    }

    func testExcerptHighlightsEveryMatch() {
        XCTAssertEqual(marked("会议 type", "会议用 ＴＹＰＥ，会议室"), "[会议]用 [ＴＹＰＥ]，[会议]室")
        XCTAssertEqual(marked("a ab", "xaby"), "x[ab]y")
        XCTAssertEqual(marked("无", "没有匹配"), "没有匹配")
        XCTAssertEqual(marked(" ", "全文"), "全文")
    }

    func testExcerptKeepsTheStartWhenTheMatchIsInTwoLines() {
        XCTAssertEqual(marked("会议", "第一行\n这里提到会议\n第三行"), "第一行\n这里提到[会议]\n第三行")
    }

    func testExcerptStartsNearAMatchFurtherDown() {
        XCTAssertEqual(marked("会议", "第一行\n第二行\n这里才提到会议\n后面"), "…这里才提到[会议]\n后面")
        XCTAssertEqual(marked("末尾", "一二三四五六七八九十一二三四五六七八九十一二三四五六七八九十一二三四五末尾了"), "…八九十一二三四五[末尾]了")
    }

    func testExcerptStartsAtAWholeWord() {
        XCTAssertEqual(marked("type", "a\nb\nopen the TypeCarrier app"), "…the [Type]Carrier app")
    }

    func testExcerptKeepsEmojiWhole() {
        XCTAssertEqual(marked("👨", "看👨‍👩‍👧"), "看[👨‍👩‍👧]")
    }

    /// The excerpt with the matched pieces in brackets.
    private func marked(_ query: String, _ text: String) -> String {
        RecordSearch(query).excerpt(of: text).map { $0.isMatch ? "[\($0.text)]" : $0.text }.joined()
    }

    func testFilterKeepsOrderAndSearchesTextOnly() {
        let records = ["b 会议", "其他", "a 会议"].map {
            CarrierRecord(kind: .outgoing, status: .received, text: $0, detail: "其他 会议", sourceDeviceName: "会议")
        }
        XCTAssertEqual(RecordSearch("会议").filter(records).map(\.text), ["b 会议", "a 会议"])
        XCTAssertEqual(RecordSearch(" ").filter(records), records)
        XCTAssertFalse(RecordSearch(" ").isActive)
    }

    /// The Mac's list is narrower than a phone, so a match leaves its first two lines sooner.
    func testNarrowerRowsShortenTheBeginningSooner() {
        let text = String(repeating: "字", count: 24) + "会议"
        XCTAssertEqual(RecordSearch("会议").excerpt(of: text).first?.text, String(repeating: "字", count: 24))
        XCTAssertEqual(RecordSearch("会议", columnsPerLine: 22).excerpt(of: text).first?.text, "…")
    }

    func testSegmentsKeepTheWholeText() {
        let text = String(repeating: "字", count: 300) + "\nＡＢＣ 会议\n会议"
        let segments = RecordSearch("abc 会议").segments(of: text)
        XCTAssertEqual(segments.map(\.text).joined(), text)
        XCTAssertEqual(segments.filter(\.isMatch).map(\.text), ["ＡＢＣ", "会议", "会议"])
        XCTAssertEqual(RecordSearch(" ").segments(of: text), [.init(text: text, isMatch: false)])
        XCTAssertEqual(RecordSearch("没有").segments(of: text), [.init(text: text, isMatch: false)])
    }
}

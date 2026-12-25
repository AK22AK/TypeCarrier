import XCTest
@testable import TypeCarrierCore

final class RecordTimelineTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }

    func testGroupsStartAtMidnightAndKeepOrder() {
        let now = date(2026, 12, 24, 13, 28)
        let dates = [
            date(2026, 12, 24, 13, 28), date(2026, 12, 24, 0, 0),
            date(2026, 12, 23, 23, 59), date(2026, 12, 23, 0, 0),
            date(2026, 12, 22, 23, 59), date(2026, 12, 17, 0, 0),
            date(2026, 12, 16, 23, 59), date(2026, 11, 24, 0, 0),
            date(2026, 11, 23, 23, 59), date(2024, 1, 1, 8, 0),
        ]
        let records = dates.map { record(.outgoing, created: $0) }
        let groups = RecordTimeGroup.group(records, calendar: calendar, now: now)
        XCTAssertEqual(groups.map(\.title), ["今天", "昨天", "过去 7 天", "过去 30 天", "更早"])
        XCTAssertEqual(groups.map(\.records.count), [2, 2, 2, 2, 2])
        XCTAssertEqual(groups.flatMap(\.records), records)
    }

    func testEmptyGroupsAreLeftOut() {
        let now = date(2026, 12, 24, 13, 28)
        XCTAssertTrue(RecordTimeGroup.group([], calendar: calendar, now: now).isEmpty)
        let groups = RecordTimeGroup.group([record(.outgoing, created: date(2026, 12, 1, 9, 0))], calendar: calendar, now: now)
        XCTAssertEqual(groups.map(\.title), ["过去 30 天"])
    }

    /// Editing a draft moves it to the top; editing a sent or received record does not.
    func testOnlyDraftsAreListedByTheirLastChange() {
        let now = date(2026, 12, 24, 13, 28)
        let old = date(2026, 12, 1, 9, 0)
        let draft = record(.draft, created: old, updated: now)
        let sent = record(.outgoing, created: old, updated: now)
        let received = record(.incoming, created: old, updated: now)
        let recent = record(.outgoing, created: date(2026, 12, 20, 9, 0))
        XCTAssertEqual(draft.listDate, now)
        XCTAssertEqual(sent.listDate, old)
        XCTAssertEqual(received.listDate, old)
        XCTAssertEqual([sent, recent, draft].sorted(by: CarrierRecord.newestFirst).map(\.id), [draft.id, recent.id, sent.id])
    }

    func testTimeText() {
        let now = date(2027, 1, 1, 13, 28)
        let cases: [(Date, grouped: String, full: String)] = [
            (date(2027, 1, 1, 0, 5), "00:05", "今天 00:05"),
            (date(2026, 12, 31, 23, 59), "23:59", "昨天 23:59"),
            (date(2026, 12, 30, 9, 30), "2026年12月30日 09:30", "2026年12月30日 09:30"),
        ]
        for (date, grouped, full) in cases {
            XCTAssertEqual(RecordTimeText.grouped(date, calendar: calendar, now: now), grouped)
            XCTAssertEqual(RecordTimeText.full(date, calendar: calendar, now: now), full)
        }
        let thisYear = date(2026, 3, 5, 9, 8)
        XCTAssertEqual(RecordTimeText.grouped(thisYear, calendar: calendar, now: date(2026, 12, 24, 13, 28)), "3月5日 09:08")
    }

    func testTimeTextStaysGregorian() {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = calendar.timeZone
        XCTAssertEqual(
            RecordTimeText.full(date(2025, 3, 5, 9, 8), calendar: buddhist, now: date(2026, 12, 24, 13, 28)),
            "2025年3月5日 09:08"
        )
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func record(_ kind: CarrierRecord.Kind, created: Date, updated: Date? = nil) -> CarrierRecord {
        CarrierRecord(kind: kind, status: kind == .draft ? .draft : .sent, text: "text", createdAt: created, updatedAt: updated ?? created)
    }
}

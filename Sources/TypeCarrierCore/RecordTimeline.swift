import Foundation

public extension CarrierRecord {
    /// The time a list sorts, groups and shows this record by: when a draft was last changed, and
    /// when anything else was sent or received, so editing it later does not move it.
    var listDate: Date { kind == .draft ? updatedAt : createdAt }

    /// List order, by `listDate`.
    static func newestFirst(_ lhs: CarrierRecord, _ rhs: CarrierRecord) -> Bool {
        lhs.listDate == rhs.listDate ? lhs.createdAt > rhs.createdAt : lhs.listDate > rhs.listDate
    }
}

/// The records of one stretch of time, under one header in a history list
/// (docs/ui-guidelines.md, 历史页布局).
public struct RecordTimeGroup: Equatable, Identifiable, Sendable {
    public let title: String
    public let records: [CarrierRecord]
    public var id: String { title }

    /// Newest group first, without empty ones. Keeps the order of the records.
    public static func group(_ records: [CarrierRecord], calendar: Calendar = .current, now: Date = Date()) -> [Self] {
        let starts: [(title: String, start: Date)] = [
            ("今天", calendar.startOfDay(now, daysAgo: 0)),
            ("昨天", calendar.startOfDay(now, daysAgo: 1)),
            ("过去 7 天", calendar.startOfDay(now, daysAgo: 7)),
            ("过去 30 天", calendar.startOfDay(now, daysAgo: 30)),
        ]
        let oldest = "更早"
        let byTitle = Dictionary(grouping: records) { record in
            starts.first { record.listDate >= $0.start }?.title ?? oldest
        }
        return (starts.map(\.title) + [oldest]).compactMap { title in
            byTitle[title].map { Self(title: title, records: $0) }
        }
    }
}

/// How lists write a record's time. The year appears only when it is not this one.
public enum RecordTimeText {
    /// Under a `RecordTimeGroup` header, which already names today and yesterday.
    public static func grouped(_ date: Date, calendar: Calendar = .current, now: Date = Date()) -> String {
        date >= calendar.startOfDay(now, daysAgo: 1) ? clock(date, calendar) : full(date, calendar: calendar, now: now)
    }

    /// Where nothing else names the day.
    public static func full(_ date: Date, calendar: Calendar = .current, now: Date = Date()) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "今天 " + clock(date, calendar) }
        if calendar.isDate(date, inSameDayAs: calendar.startOfDay(now, daysAgo: 1)) { return "昨天 " + clock(date, calendar) }
        // Always the Gregorian date, whichever calendar the device uses.
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let day = gregorian.dateComponents([.year, .month, .day], from: date)
        let year = day.year == gregorian.component(.year, from: now) ? "" : "\(day.year ?? 0)年"
        return "\(year)\(day.month ?? 0)月\(day.day ?? 0)日 " + clock(date, calendar)
    }

    private static func clock(_ date: Date, _ calendar: Calendar) -> String {
        let time = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)
    }
}

private extension Calendar {
    func startOfDay(_ now: Date, daysAgo days: Int) -> Date {
        let today = startOfDay(for: now)
        return date(byAdding: .day, value: -days, to: today) ?? today
    }
}

import AppKit
import Combine
import TypeCarrierCore

/// The pages of the main window's right side.
enum MainPage: String {
    case records, connections, general, diagnostics, about

    /// The settings pages, in the order they are shown.
    static let settings: [MainPage] = [.general, .diagnostics, .about]

    var title: String {
        switch self {
        case .records: "接收历史"
        case .connections: "连接"
        case .general: "通用"
        case .diagnostics: "诊断"
        case .about: "关于"
        }
    }
}

/// What the main window shows: the received records, filtered and grouped once per change instead
/// of on every render, plus the selection. Views watch this rather than the whole store, so
/// connection and paste updates do not lay the window out again.
@MainActor
final class ReceivedHistoryModel: ObservableObject {
    /// Newest received first. An edit or a paste result changes `updatedAt`, so sorting by
    /// `createdAt` keeps a record where it is.
    @Published private(set) var records: [CarrierRecord] = []
    @Published private(set) var groups: [ReceivedRecordTimeGroup] = []
    @Published private(set) var filterOptions: [ReceivedAppFilterOption] = []
    /// Device names more than one device sent under; their rows also show part of the device ID.
    @Published private(set) var ambiguousSourceNames: Set<String> = []
    /// Not remembered across launches.
    @Published private(set) var appFilter: ReceivedAppFilter = .all
    /// Combined with the app filter. Not remembered across launches.
    @Published private(set) var searchText = ""
    private(set) var search = RecordSearch("")
    /// Changes when the search field should take the focus (⌘F).
    @Published private(set) var searchFocusRequest = 0
    @Published private(set) var selectedID: UUID?
    /// Changes when a selection was refused (unsaved edits kept), so the list shows the old one again.
    @Published private(set) var selectionRevision = 0
    /// What the right side shows; the selection is kept underneath the other pages.
    @Published private(set) var page: MainPage = .records

    private var allRecords: [CarrierRecord] = []
    private let editor: ReceivedRecordEditor
    private var cancellables: Set<AnyCancellable> = []
    /// Runs the action once unsaved edits are saved or discarded; set by the coordinator.
    var resolveEdits: (_ onCancel: @escaping () -> Void, _ action: @escaping () -> Void) -> Void = { _, action in action() }

    init(store: MacCarrierStore, editor: ReceivedRecordEditor) {
        self.editor = editor
        store.$records
            .sink { [weak self] records in self?.update(records) }
            .store(in: &cancellables)
        editor.$recordID
            .dropFirst()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.ensureSelection() }
            .store(in: &cancellables)
        // "今天" becomes "昨天" at midnight even when nothing arrives.
        NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshVisible() }
            .store(in: &cancellables)
    }

    /// The record on screen. None while another page covers it, so ⌘C and ⌫ cannot act on a
    /// record the user does not see.
    var selectedRecord: CarrierRecord? { page == .records ? keptRecord : nil }

    /// The record being edited stays shown even after the history dropped it.
    private var keptRecord: CarrierRecord? {
        records.first { $0.id == selectedID } ?? (editor.recordID != nil && editor.recordID == selectedID ? editor.targetRecord : nil)
    }

    /// There are records, but none match the search.
    var hasNoSearchResults: Bool { search.isActive && records.isEmpty && !allRecords.isEmpty }

    func select(_ id: UUID?) {
        // A pruned row must not dismiss its still-visible draft.
        if id == nil, editor.recordID == selectedID { return }
        if page != .records {
            // Nothing is being edited here: opening the page resolved that.
            guard let id else { return }
            selectedID = id
            page = .records
            return
        }
        guard id != selectedID else { return }
        resolveEdits({ [weak self] in self?.selectionRevision &+= 1 }) { [weak self] in self?.selectedID = id }
    }

    /// Another page stays until a record is chosen; text arriving meanwhile does not switch back.
    func show(_ page: MainPage) {
        guard page != self.page else { return }
        resolveEdits({}) { [weak self] in self?.page = page }
    }

    /// Keeps the selected record when the filter still shows it; otherwise selects the first one
    /// it shows, after any unsaved edit is resolved (cancelling keeps the old filter).
    func selectFilter(_ filter: ReceivedAppFilter) {
        guard filter != appFilter else { return }
        let shown = search.filter(allRecords.filter(filter.matches))
        if let selectedID, shown.contains(where: { $0.id == selectedID }) {
            appFilter = filter
            refreshVisible()
            return
        }
        resolveEdits({}) { [weak self] in
            guard let self else { return }
            appFilter = filter
            selectedID = shown.first?.id
            refreshVisible()
        }
    }

    /// Same selection rule as the filter, but typing never asks about unsaved edits: the record
    /// being edited stays on the right until another one is chosen.
    func setSearchText(_ text: String) {
        guard text != searchText else { return }
        searchText = text
        // The list is narrower than a phone; this fits its minimum width.
        let search = RecordSearch(text, columnsPerLine: 22)
        guard search != self.search else { return }
        self.search = search
        updateFilterOptions()
        refreshVisible()
        ensureSelection()
    }

    func focusSearch() { searchFocusRequest &+= 1 }

    private func update(_ records: [CarrierRecord]) {
        allRecords = records.filter { $0.kind == .incoming }.sorted { $0.createdAt > $1.createdAt }
        updateFilterOptions()
        ambiguousSourceNames = Self.sourceNamesUsedByMoreThanOneDevice(allRecords)
        // Back to every app once the chosen app has no records left, or only one app remains
        // (the menu is hidden then, so the filter could not be cleared).
        if appFilter != .all, filterOptions.count < 2 || !filterOptions.contains(where: { $0.filter == appFilter }) {
            appFilter = .all
        }
        let previousIndex = self.records.firstIndex { $0.id == selectedID }
        refreshVisible()
        ensureSelection(near: previousIndex)
    }

    /// Always the same apps in the same order; while searching, each count is what choosing it shows.
    private func updateFilterOptions() {
        var options = ReceivedAppFilterOption.options(for: allRecords)
        if search.isActive {
            let counts = Dictionary(grouping: search.filter(allRecords), by: ReceivedAppFilter.key).mapValues(\.count)
            for index in options.indices { options[index].count = counts[options[index].filter] ?? 0 }
        }
        filterOptions = options
    }

    private func refreshVisible() {
        records = search.filter(appFilter == .all ? allRecords : allRecords.filter(appFilter.matches))
        groups = ReceivedRecordTimeGroup.group(records)
    }

    /// Selects the neighbour of a deleted record, or the newest one.
    private func ensureSelection(near index: Int? = nil) {
        guard keptRecord == nil else { return }
        let next = index.flatMap { records.isEmpty ? nil : records[min($0, records.count - 1)].id } ?? records.first?.id
        if next != selectedID { selectedID = next }
    }

    private static func sourceNamesUsedByMoreThanOneDevice(_ records: [CarrierRecord]) -> Set<String> {
        var deviceIDsByName: [String: Set<String>] = [:]
        for record in records {
            guard let name = record.sourceDeviceName, let deviceID = record.sourceDeviceID else { continue }
            deviceIDsByName[name, default: []].insert(deviceID)
        }
        return Set(deviceIDsByName.filter { $0.value.count > 1 }.keys)
    }
}

/// Which received records the list shows: all of them, those pasted into one app, or those with
/// no app (older records, saved before the app was recorded).
enum ReceivedAppFilter: Hashable {
    case all
    /// Keyed by bundle ID, or by name when a record has no bundle ID.
    case app(String)
    case unrecorded

    static func key(for record: CarrierRecord) -> ReceivedAppFilter {
        guard let name = record.targetAppName, !name.isEmpty else { return .unrecorded }
        if let bundleIdentifier = record.targetBundleIdentifier, !bundleIdentifier.isEmpty {
            return .app(bundleIdentifier)
        }
        return .app(name)
    }

    func matches(_ record: CarrierRecord) -> Bool {
        self == .all || Self.key(for: record) == self
    }
}

/// One entry of the app filter menu, built from the apps the records actually went to.
struct ReceivedAppFilterOption: Identifiable, Equatable {
    let filter: ReceivedAppFilter
    let name: String
    let bundleIdentifier: String?
    var count: Int
    var id: ReceivedAppFilter { filter }

    /// Apps by count (most first, then name); records with no app last. The name comes from the
    /// newest record, so a renamed app shows its current name.
    static func options(for records: [CarrierRecord]) -> [Self] {
        var byFilter: [ReceivedAppFilter: Self] = [:]
        for record in records {
            let filter = ReceivedAppFilter.key(for: record)
            byFilter[filter, default: Self(filter: filter, name: record.targetAppName ?? "", bundleIdentifier: record.targetBundleIdentifier, count: 0)].count += 1
        }
        let unrecorded = byFilter.removeValue(forKey: .unrecorded)
        return byFilter.values.sorted {
            $0.count != $1.count ? $0.count > $1.count : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        } + (unrecorded.map { [$0] } ?? [])
    }
}

struct ReceivedRecordTimeGroup: Identifiable {
    let title: String
    let records: [CarrierRecord]
    var id: String { title }

    static func group(_ records: [CarrierRecord], calendar: Calendar = .current, now: Date = Date()) -> [Self] {
        let today = calendar.startOfDay(for: now)
        func daysAgo(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: today) ?? today }
        let starts: [(title: String, start: Date)] = [
            ("今天", today), ("昨天", daysAgo(1)), ("过去 7 天", daysAgo(7)), ("过去 30 天", daysAgo(30)), ("更早", .distantPast),
        ]
        let byTitle = Dictionary(grouping: records) { record in
            starts.first { record.createdAt >= $0.start }?.title ?? "更早"
        }
        return starts.compactMap { entry in byTitle[entry.title].map { Self(title: entry.title, records: $0) } }
    }
}

/// Row and title times: the clock time for today and yesterday (the group header names the day),
/// with the date before that, and the year only when it is not this one.
enum ReceivedTimeText {
    static func row(_ date: Date, calendar: Calendar = .current, now: Date = Date()) -> String {
        if calendar.isDateInToday(date) || calendar.isDateInYesterday(date) { return format(date, "HH:mm") }
        return dated(date, calendar: calendar, now: now)
    }

    static func full(_ date: Date, calendar: Calendar = .current, now: Date = Date()) -> String {
        if calendar.isDateInToday(date) { return "今天 " + format(date, "HH:mm") }
        if calendar.isDateInYesterday(date) { return "昨天 " + format(date, "HH:mm") }
        return dated(date, calendar: calendar, now: now)
    }

    /// Shown after the received time, so the day is left out when it is the same one.
    static func edited(_ date: Date, received: Date, calendar: Calendar = .current) -> String {
        calendar.isDate(date, inSameDayAs: received) ? format(date, "HH:mm") : full(date, calendar: calendar)
    }

    private static func dated(_ date: Date, calendar: Calendar, now: Date) -> String {
        format(date, calendar.isDate(date, equalTo: now, toGranularity: .year) ? "M月d日 HH:mm" : "yyyy年M月d日 HH:mm")
    }

    private static func format(_ date: Date, _ pattern: String) -> String {
        date.formatted(Date.VerbatimFormatStyle(format: formats[pattern]!, locale: Locale(identifier: "zh_CN"), timeZone: .current, calendar: .current))
    }

    private static let formats: [String: Date.FormatString] = [
        "HH:mm": "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
        "M月d日 HH:mm": "\(month: .defaultDigits)月\(day: .defaultDigits)日 \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
        "yyyy年M月d日 HH:mm": "\(year: .defaultDigits)年\(month: .defaultDigits)月\(day: .defaultDigits)日 \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
    ]
}

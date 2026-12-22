import AppKit
import SwiftUI
import TypeCarrierCore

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
struct ReceivedAppFilterOption: Identifiable {
    let filter: ReceivedAppFilter
    let name: String
    let bundleIdentifier: String?
    let count: Int
    var id: ReceivedAppFilter { filter }

    /// Apps by count (most first, then name); records with no app last. The name comes from the
    /// newest record, so a renamed app shows its current name.
    static func options(for records: [CarrierRecord]) -> [Self] {
        var order: [ReceivedAppFilter] = []
        var byFilter: [ReceivedAppFilter: Self] = [:]
        for record in records {
            let filter = ReceivedAppFilter.key(for: record)
            if let existing = byFilter[filter] {
                byFilter[filter] = Self(filter: filter, name: existing.name, bundleIdentifier: existing.bundleIdentifier, count: existing.count + 1)
            } else {
                order.append(filter)
                byFilter[filter] = Self(filter: filter, name: record.targetAppName ?? "", bundleIdentifier: record.targetBundleIdentifier, count: 1)
            }
        }
        let apps = order.filter { $0 != .unrecorded }.compactMap { byFilter[$0] }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return apps + (byFilter[.unrecorded].map { [$0] } ?? [])
    }
}

struct ReceivedRecordsListPane: View {
    /// The records the current app filter shows.
    let records: [CarrierRecord]
    let appFilterOptions: [ReceivedAppFilterOption]
    let appFilter: ReceivedAppFilter
    let onSelectAppFilter: (ReceivedAppFilter) -> Void
    @Binding var selectedRecordID: UUID?
    @ObservedObject var store: MacCarrierStore
    @ObservedObject var editor: ReceivedRecordEditor
    let selectionRevision: Int
    let onDelete: ([CarrierRecord]) -> Void

    @State private var pendingDeletion: [CarrierRecord] = []

    /// Device names that more than one device sent under, computed once per render rather than per row.
    static func sourceNamesUsedByMoreThanOneDevice(_ records: [CarrierRecord]) -> Set<String> {
        var deviceIDsByName: [String: Set<String>] = [:]
        for record in records {
            guard let name = record.sourceDeviceName, let deviceID = record.sourceDeviceID else { continue }
            deviceIDsByName[name, default: []].insert(deviceID)
        }
        return Set(deviceIDsByName.filter { $0.value.count > 1 }.keys)
    }

    var body: some View {
        // Judged on the whole history, as the detail pane does, so a filter doesn't change the rows.
        let ambiguousSourceNames = Self.sourceNamesUsedByMoreThanOneDevice(store.receivedHistory)
        return List(selection: Binding<ManagementSelection<UUID>?>(
            get: { selectedRecordID.map { ManagementSelection(value: $0, revision: selectionRevision) } },
            set: { selectedRecordID = $0?.value }
        )) {
            // The empty state lives in the detail pane; the header already shows the count.
            ForEach(groupedRecords) { group in
                Section {
                    ForEach(group.records) { record in
                        ReceivedRecordRow(record: record, showsSourceIdentity: record.sourceDeviceName.map(ambiguousSourceNames.contains) ?? false)
                            .tag(ManagementSelection(value: record.id, revision: selectionRevision))
                    }
                    .onDelete { offsets in
                        requestDeletion(offsets.map { group.records[$0] })
                    }
                } header: {
                    Text(group.title)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .textCase(nil)
                        .padding(.bottom, 2)
                } footer: {
                    if !group.isLast {
                        Spacer(minLength: 0)
                            .frame(height: 8)
                    }
                }
            }
        }
        .listStyle(.plain)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("已接收文本").fontWeight(.medium)
                    Spacer()
                    Text("\(records.count) 条").font(.system(size: 12)).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                if appFilter != .all, let option = appFilterOptions.first(where: { $0.filter == appFilter }) {
                    ReceivedAppFilterBar(option: option) { onSelectAppFilter(.all) }
                        .padding(.horizontal, 12).padding(.bottom, 6)
                }
            }
        }
        .toolbar {
            if appFilterOptions.count > 1 {
                ToolbarItem(placement: .primaryAction) {
                    ReceivedAppFilterMenu(options: appFilterOptions, filter: appFilter, totalCount: store.receivedHistory.count, onSelect: onSelectAppFilter)
                }
            }
        }
        .alert("删除接收记录？", isPresented: Binding(get: { !pendingDeletion.isEmpty }, set: { if !$0 { pendingDeletion = [] } })) {
            Button("取消", role: .cancel) { pendingDeletion = [] }
            Button("删除", role: .destructive) {
                onDelete(pendingDeletion)
                pendingDeletion = []
            }
        } message: {
            Text(pendingDeletion.contains(where: { $0.id == editor.recordID }) && editor.hasChanges
                 ? "记录和未保存的修改都会删除，无法恢复。" : "删除后无法恢复。")
        }
    }

    /// Same rule on every app: one record is deleted at once; several, or one with unsaved edits,
    /// ask first.
    private func requestDeletion(_ records: [CarrierRecord]) {
        let losesEdits = records.contains(where: { $0.id == editor.recordID }) && editor.hasChanges
        if records.count == 1, !losesEdits {
            onDelete(records)
        } else {
            pendingDeletion = records
        }
    }

    private var groupedRecords: [ReceivedRecordTimeGroup] {
        ReceivedRecordTimeGroup.group(records)
    }
}

/// The app filter: a toolbar button whose menu lists the apps the records went to. Filled and
/// tinted while a filter is on, like Mail's filter button.
private struct ReceivedAppFilterMenu: View {
    let options: [ReceivedAppFilterOption]
    let filter: ReceivedAppFilter
    let totalCount: Int
    let onSelect: (ReceivedAppFilter) -> Void

    var body: some View {
        Menu {
            Picker("按应用筛选", selection: Binding(get: { filter }, set: onSelect)) {
                Text("全部应用").badge(totalCount).tag(ReceivedAppFilter.all)
                Divider()
                ForEach(options.filter { $0.filter != .unrecorded }) { option in
                    Label {
                        Text(option.name)
                    } icon: {
                        if let icon = AppIconCache.menuIcon(for: option.bundleIdentifier) {
                            Image(nsImage: icon)
                        }
                    }
                    .badge(option.count)
                    .tag(option.filter)
                }
                if let unrecorded = options.first(where: { $0.filter == .unrecorded }) {
                    Divider()
                    Text("未记录应用").badge(unrecorded.count).tag(ReceivedAppFilter.unrecorded)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Label("按应用筛选", systemImage: filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                .labelStyle(.iconOnly)
                .foregroundStyle(filter == .all ? AnyShapeStyle(.primary) : AnyShapeStyle(Color.accentColor))
        }
        .menuIndicator(.hidden)
        .help("按应用筛选")
        .accessibilityIdentifier("receivedAppFilter")
    }
}

/// Under the list header while a filter is on: which app is shown, and a button to show all.
private struct ReceivedAppFilterBar: View {
    let option: ReceivedAppFilterOption
    let onClear: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text("只看")
            if option.filter == .unrecorded {
                Text("未记录应用")
            } else {
                if let icon = AppIconCache.icon(for: option.bundleIdentifier) {
                    Image(nsImage: icon).resizable().interpolation(.high).frame(width: 14, height: 14)
                }
                Text(option.name).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(action: onClear) {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .help("显示全部应用")
            .accessibilityLabel("显示全部应用")
        }
        .font(.system(size: 12))
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
    }
}

private struct ReceivedRecordTimeGroup: Identifiable {
    let id: String
    let title: String
    let records: [CarrierRecord]
    let isFirst: Bool
    let isLast: Bool

    static func group(_ records: [CarrierRecord], calendar: Calendar = .current, now: Date = Date()) -> [Self] {
        let todayStart = calendar.startOfDay(for: now)
        let weekStart = calendar.date(byAdding: .day, value: -7, to: todayStart) ?? todayStart
        let monthStart = calendar.date(byAdding: .month, value: -1, to: todayStart) ?? todayStart

        var today: [CarrierRecord] = []
        var pastWeek: [CarrierRecord] = []
        var pastMonth: [CarrierRecord] = []
        var older: [CarrierRecord] = []

        for record in records {
            let timestamp = record.updatedAt
            if calendar.isDate(timestamp, inSameDayAs: now) {
                today.append(record)
            } else if timestamp >= weekStart {
                pastWeek.append(record)
            } else if timestamp >= monthStart {
                pastMonth.append(record)
            } else {
                older.append(record)
            }
        }

        let buckets = [
            ("today", "今天", today),
            ("pastWeek", "过去一周", pastWeek),
            ("pastMonth", "过去一个月", pastMonth),
            ("older", "更早", older)
        ]
        .filter { !$0.2.isEmpty }

        return buckets.enumerated()
        .map { index, bucket in
            Self(
                id: bucket.0,
                title: bucket.1,
                records: bucket.2,
                isFirst: index == 0,
                isLast: index == buckets.count - 1
            )
        }
    }
}

private struct ReceivedRecordRow: View {
    let record: CarrierRecord
    let showsSourceIdentity: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(record.text)
                .font(.system(size: 13))
                .lineLimit(2)

            // Same rule as the phones' history: a mark before the time only when something went
            // wrong (here: the paste failed); the detail pane says what.
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if record.status == .pasteFailed {
                    StatusMark(.warning, size: 11)
                        .accessibilityLabel(CarrierCopy.Receiver.recordPasteFailed)
                }
                Text(recordMetadataText)
                    .monospacedDigit()
                if let targetAppName = record.targetAppName, !targetAppName.isEmpty {
                    TargetAppLabel(name: targetAppName, bundleIdentifier: record.targetBundleIdentifier, iconSize: 13, iconOnly: true)
                        .layoutPriority(1)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                }
                Spacer(minLength: 0)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 4)
    }

    private var recordMetadataText: String {
        let timestamp = CarrierRecordTimestampFormatter.historyListText(for: record.updatedAt)
        guard let sourceDeviceName = record.sourceDeviceName, !sourceDeviceName.isEmpty else {
            return timestamp
        }

        return "\(timestamp) · 来自 \(sourceDeviceName)\(showsSourceIdentity ? record.sourceDeviceID.map { " · \($0.suffix(8))" } ?? "" : "")"
    }
}

struct ReceivedRecordDetail: View {
    let record: CarrierRecord
    @ObservedObject var store: MacCarrierStore
    let coordinator: MacAppCoordinator
    @ObservedObject private var editor: ReceivedRecordEditor
    let showsSourceIdentity: Bool
    @FocusState private var editorFocused: Bool

    init(record: CarrierRecord, store: MacCarrierStore, coordinator: MacAppCoordinator, showsSourceIdentity: Bool) {
        self.record = record
        self.store = store
        self.coordinator = coordinator
        self.editor = coordinator.recordEditor
        self.showsSourceIdentity = showsSourceIdentity
    }

    private var isEditing: Bool { editor.recordID == record.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            timestampMetadata
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if isEditing {
                editingContent
            } else {
                readingContent
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 24)
        .padding(.bottom, isEditing ? 14 : 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .toolbar {
            // Keeps the record's buttons at the window's trailing edge when the list adds its own.
            ToolbarSpacer(.flexible, placement: .primaryAction)
            ToolbarItemGroup(placement: .primaryAction) {
                if isEditing {
                    Button("取消") { editor.discard() }
                        .help("放弃本次编辑")
                        .accessibilityIdentifier("cancelRecordEdit")
                    Button("保存") { coordinator.saveRecordEdits() }
                        .keyboardShortcut("s", modifiers: .command)
                        .disabled(!editor.hasChanges)
                        .accessibilityIdentifier("saveRecordEdit")
                } else {
                    recordActionButtons
                }
            }
            .sharedBackgroundVisibility(.visible)
        }
    }

    private var readingContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(verbatim: record.text)
                    .font(.system(size: 13, weight: .regular))
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("receivedRecordBody")
                if let detail = PasteFailureGuidance.userFacingRecordDetail(status: record.status, detail: record.detail) {
                    StatusNote(detail, level: .warning, cornerRadius: 10)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var editingContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextEditor(text: $editor.draft)
                .font(.system(size: 13, weight: .regular))
                .scrollContentBackground(.hidden)
                .focused($editorFocused)
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
                        .allowsHitTesting(false)
                }
                .accessibilityLabel("编辑接收文本")
                .accessibilityIdentifier("receivedRecordEditor")
                .onAppear { editorFocused = true }
                .onDisappear { editorFocused = false }
            if let error = editor.saveError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(StatusLevel.error.color)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("recordEditSaveError")
            }
        }
    }

    @ViewBuilder private var recordActionButtons: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(record.text, forType: .string)
        } label: { Label("复制", systemImage: "doc.on.doc") }
            .labelStyle(.iconOnly)
            .help("复制全文")
        Button { editor.begin(record) } label: { Label("编辑", systemImage: "square.and.pencil") }
            .labelStyle(.iconOnly)
            .help("编辑")
            .accessibilityIdentifier("editReceivedRecord")
        // One record, not being edited (this button only shows outside editing): no confirmation.
        Button(role: .destructive) { coordinator.deleteConfirmedRecords([record]) } label: { Label("删除", systemImage: "trash") }
            .labelStyle(.iconOnly)
            .help("删除")
    }

    private var timestampMetadata: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(receivedMetadataText)

            if let targetAppName = record.targetAppName, !targetAppName.isEmpty {
                HStack(spacing: 4) {
                    Text("粘贴到")
                    TargetAppLabel(name: targetAppName, bundleIdentifier: record.targetBundleIdentifier)
                }
            }

            if hasVisibleModificationTimestamp {
                Text("修改于 \(CarrierRecordTimestampFormatter.historyListText(for: record.updatedAt))")
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .monospacedDigit()
    }

    private var hasVisibleModificationTimestamp: Bool {
        abs(record.updatedAt.timeIntervalSince(record.createdAt)) >= 1
    }

    private var receivedMetadataText: String {
        let timestamp = CarrierRecordTimestampFormatter.historyListText(for: record.createdAt)
        guard let sourceDeviceName = record.sourceDeviceName, !sourceDeviceName.isEmpty else {
            return "接收于 \(timestamp)"
        }

        return "接收于 \(timestamp) · 来自 \(sourceDeviceName)\(showsSourceIdentity ? record.sourceDeviceID.map { " · \($0.suffix(8))" } ?? "" : "")"
    }

}

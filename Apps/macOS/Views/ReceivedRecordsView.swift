import AppKit
import SwiftUI
import TypeCarrierCore

struct ReceivedRecordsList: View {
    @ObservedObject var history: ReceivedHistoryModel
    let coordinator: MacAppCoordinator
    @State private var confirmsLosingEdits = false
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        List(selection: Binding<RecordSelection?>(
            get: { history.page != .records ? nil : history.selectedID.map { RecordSelection(id: $0, revision: history.selectionRevision) } },
            set: { history.select($0?.id) }
        )) {
            ForEach(history.groups) { group in
                Section(group.title) {
                    ForEach(group.records) { record in
                        ReceivedRecordRow(record: record, search: history.search, showsSourceIdentity: record.sourceDeviceName.map(history.ambiguousSourceNames.contains) ?? false)
                            .equatable()
                            .tag(RecordSelection(id: record.id, revision: history.selectionRevision))
                            .contextMenu { rowMenu(record) }
                            .swipeActions { Button("删除", role: .destructive) { delete(record) } }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if history.hasNoSearchResults {
                ContentUnavailableView(CarrierCopy.Shared.historySearchNoResults, systemImage: "magnifyingglass")
                    .allowsHitTesting(false)
            }
        }
        .searchable(
            text: Binding(get: { history.searchText }, set: { history.setSearchText($0) }),
            placement: .sidebar,
            prompt: CarrierCopy.Shared.historySearchPrompt
        )
        .searchFocused($isSearchFocused)
        .onChange(of: history.searchFocusRequest) { isSearchFocused = true }
        .onDeleteCommand { if let record = history.selectedRecord { delete(record) } }
        .onCopyCommand { history.selectedRecord.map { [NSItemProvider(object: $0.text as NSString)] } ?? [] }
        .safeAreaBar(edge: .top, spacing: 0) {
            if history.appFilter != .all, let option = history.filterOptions.first(where: { $0.filter == history.appFilter }) {
                ReceivedAppFilterBar(option: option) { history.selectFilter(.all) }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 4)
            }
        }
        .safeAreaBar(edge: .bottom, spacing: 0) {
            ReceiverIssueBar(store: coordinator.store) { coordinator.show(.diagnostics) }
        }
        .toolbar {
            if history.filterOptions.count > 1 {
                ToolbarSpacer(.flexible)
                ToolbarItem {
                    ReceivedAppFilterMenu(options: history.filterOptions, filter: history.appFilter, onSelect: history.selectFilter)
                }
            }
        }
        .alert("删除这条记录？", isPresented: $confirmsLosingEdits) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { history.selectedRecord.map { coordinator.deleteConfirmedRecords([$0]) } }
        } message: {
            Text("记录和未保存的修改都会删除，无法恢复。")
        }
    }

    @ViewBuilder private func rowMenu(_ record: CarrierRecord) -> some View {
        Button("复制", systemImage: "doc.on.doc") { coordinator.copy(record) }
        Button("编辑", systemImage: "square.and.pencil") { edit(record) }
        Divider()
        Button("删除", systemImage: "trash", role: .destructive) { delete(record) }
    }

    private func edit(_ record: CarrierRecord) {
        guard coordinator.recordEditor.recordID != record.id else { return }
        coordinator.resolveRecordEdits {
            history.select(record.id)
            coordinator.recordEditor.begin(record)
        }
    }

    /// Same rule on every app: one record is deleted at once, unless it has unsaved edits.
    private func delete(_ record: CarrierRecord) {
        coordinator.finishRecordTextComposition()
        if coordinator.recordEditor.recordID == record.id, coordinator.recordEditor.hasChanges {
            confirmsLosingEdits = true
        } else {
            coordinator.deleteConfirmedRecords([record])
        }
    }
}

/// Reapply a refused List selection without rebuilding rows or their scroll position.
private struct RecordSelection: Hashable {
    let id: UUID
    let revision: Int
}

private struct ReceivedRecordRow: View, Equatable {
    let record: CarrierRecord
    let search: RecordSearch
    let showsSourceIdentity: Bool
    @Environment(\.backgroundProminence) private var backgroundProminence

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.record == rhs.record && lhs.search == rhs.search && lhs.showsSourceIdentity == rhs.showsSourceIdentity
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AppIconView(bundleIdentifier: record.targetBundleIdentifier, size: 26)
                .help(record.targetAppName.map { "粘贴到 \($0)" } ?? "")
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(preview)
                    .lineLimit(2)
                HStack(spacing: 4) {
                    // Same rule as the phones' history: a mark before the time only when something
                    // went wrong (here: the paste failed); the detail pane says what.
                    if record.status == .pasteFailed {
                        StatusMark(.warning, size: 10)
                            .accessibilityLabel(CarrierCopy.Receiver.recordPasteFailed)
                    }
                    Text(metadata)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }

    /// Two lines at most, so blank lines and the rest of a long text are not laid out.
    /// While searching, the matches are highlighted and the row starts near the first one.
    private var preview: AttributedString {
        guard search.isActive else { return AttributedString(Self.joinedLines(record.text.prefix(160))) }
        // The selected row is solid accent colour while the list has the focus.
        let isOnAccent = backgroundProminence == .increased
        return .highlighting(search.excerpt(of: Self.joinedLines(record.text[...])), color: isOnAccent ? .white.opacity(0.3) : .searchMatch)
    }

    private static func joinedLines(_ text: Substring) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    private var metadata: String {
        let time = ReceivedTimeText.row(record.createdAt)
        guard let source = record.sourceText(showsIdentity: showsSourceIdentity) else { return time }
        return "\(time) · \(source)"
    }
}

private extension Color {
    static let searchMatch = Color.accentColor.opacity(0.18)
}

private extension AttributedString {
    static func highlighting(_ segments: [RecordSearch.Segment], color: Color) -> Self {
        segments.reduce(into: AttributedString()) { result, segment in
            var piece = AttributedString(segment.text)
            if segment.isMatch { piece.backgroundColor = color }
            result += piece
        }
    }
}

private extension CarrierRecord {
    /// The sending device; with part of its ID when another device uses the same name.
    func sourceText(showsIdentity: Bool) -> String? {
        guard let sourceDeviceName, !sourceDeviceName.isEmpty else { return nil }
        guard showsIdentity, let sourceDeviceID else { return sourceDeviceName }
        return "\(sourceDeviceName) (\(sourceDeviceID.suffix(4)))"
    }
}

struct ReceivedRecordDetail: View {
    @ObservedObject var history: ReceivedHistoryModel
    let coordinator: MacAppCoordinator
    @ObservedObject private var editor: ReceivedRecordEditor
    @State private var copiedID: UUID?
    @State private var width: CGFloat = 490

    init(history: ReceivedHistoryModel, coordinator: MacAppCoordinator) {
        self.history = history
        self.coordinator = coordinator
        editor = coordinator.recordEditor
    }

    private var isEditing: Bool { editor.recordID != nil && editor.recordID == history.selectedID }

    var body: some View {
        Group {
            if let record = history.selectedRecord {
                if isEditing {
                    RecordEditorBody(editor: editor)
                } else {
                    RecordReadingBody(record: record, search: history.search).id(record.id)
                }
            } else if history.hasNoSearchResults {
                // The list says that nothing matches.
                Color.clear
            } else {
                EmptyHistoryView(receiver: coordinator.store.v2Receiver)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Not onGeometryChange: when the window first opens, the width goes 490, 220, 490 within one
        // layout and that never reports the last change, which left the title cut short.
        .background {
            GeometryReader { proxy in
                Color.clear.onChange(of: proxy.size.width, initial: true) { width = $1 }
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                if let record = history.selectedRecord {
                    RecordTitle(record: record, showsSourceIdentity: record.sourceDeviceName.map(history.ambiguousSourceNames.contains) ?? false)
                        // A toolbar item that doesn't fit is dropped, so it gets what the buttons leave.
                        .frame(width: max(120, width - RecordTitle.reservedWidth), alignment: .leading)
                }
            }
            .sharedBackgroundVisibility(.hidden)
            // Always the same three items, so choosing another record never rebuilds the toolbar.
            ToolbarSpacer(.flexible, placement: .primaryAction)
            ToolbarItemGroup(placement: .primaryAction) {
                if isEditing {
                    Button("取消") { editor.discard() }
                        .accessibilityIdentifier("cancelRecordEdit")
                    Button("保存") { coordinator.saveRecordEdits() }
                        .keyboardShortcut("s", modifiers: .command)
                        .disabled(!editor.hasChanges)
                        .accessibilityIdentifier("saveRecordEdit")
                } else {
                    recordActionButtons
                }
            }
        }
        .task(id: copiedID) {
            guard copiedID != nil else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copiedID = nil }
        }
        // Also on appearing: editing can start from the list while another page is shown.
        .onChange(of: editor.recordID, initial: true) { _, _ in coordinator.updateEditingCloseGuard() }
    }

    @ViewBuilder private var recordActionButtons: some View {
        let record = history.selectedRecord
        let isCopied = copiedID != nil && copiedID == record?.id
        Button {
            guard let record else { return }
            coordinator.copy(record)
            copiedID = record.id
        } label: {
            Label(isCopied ? "已复制" : "复制", systemImage: isCopied ? "checkmark" : "doc.on.doc")
                .contentTransition(.symbolEffect(.replace))
                .animation(.default, value: isCopied)
        }
        .help("复制全文")
        .disabled(record == nil)
        Button("编辑", systemImage: "square.and.pencil") { record.map(editor.begin) }
            .help("编辑")
            .disabled(record == nil)
            .accessibilityIdentifier("editReceivedRecord")
        // One record, not being edited (this button only shows outside editing): no confirmation.
        Button("删除", systemImage: "trash") { record.map { coordinator.deleteConfirmedRecords([$0]) } }
            .help("删除")
            .disabled(record == nil)
    }
}

/// Reading and editing share these, so the text does not move when editing starts.
private enum RecordTextLayout {
    static let font = Font.system(size: 15)
    static let lineSpacing: CGFloat = 6
    /// NSTextView sets the same font one point tighter than Text.
    static let editorLineSpacing: CGFloat = 7
    static let maxWidth: CGFloat = 640
    static let horizontalPadding: CGFloat = 28
    static let topPadding: CGFloat = 16
    /// NSTextView insets its lines by this much on each side.
    static let editorInset: CGFloat = 5
}

private struct RecordReadingBody: View {
    let record: CarrierRecord
    let search: RecordSearch

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(AttributedString.highlighting(search.segments(of: record.text), color: .searchMatch))
                    .font(RecordTextLayout.font)
                    .lineSpacing(RecordTextLayout.lineSpacing)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("receivedRecordBody")
                if let detail = PasteFailureGuidance.userFacingRecordDetail(status: record.status, detail: record.detail) {
                    StatusNote(detail, level: .warning, cornerRadius: 10)
                        .padding(.top, 18)
                }
            }
            .frame(maxWidth: RecordTextLayout.maxWidth, alignment: .leading)
            .padding(.horizontal, RecordTextLayout.horizontalPadding)
            .padding(.vertical, RecordTextLayout.topPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct RecordEditorBody: View {
    @ObservedObject var editor: ReceivedRecordEditor
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextEditor(text: $editor.draft)
                .font(RecordTextLayout.font)
                .lineSpacing(RecordTextLayout.editorLineSpacing)
                // The editor's own color is brighter than the text it replaces.
                .foregroundStyle(.primary)
                .scrollContentBackground(.hidden)
                .scrollEdgeEffectStyle(.soft, for: .top)
                .focused($isFocused)
                .frame(maxWidth: RecordTextLayout.maxWidth + RecordTextLayout.editorInset * 2, maxHeight: .infinity)
                .padding(.horizontal, -RecordTextLayout.editorInset)
                .accessibilityLabel("编辑接收文本")
                .accessibilityIdentifier("receivedRecordEditor")
            if let error = editor.saveError {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(StatusLevel.error.color)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("recordEditSaveError")
            }
        }
        .padding(.horizontal, RecordTextLayout.horizontalPadding)
        .padding(.top, RecordTextLayout.topPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { isFocused = true }
    }
}

/// In the toolbar, as the title of the text below: the app it went to, then when, from which device
/// and when it was edited.
private struct RecordTitle: View {
    /// The three buttons and the margins beside them.
    static let reservedWidth: CGFloat = 145

    let record: CarrierRecord
    let showsSourceIdentity: Bool

    var body: some View {
        HStack(spacing: 8) {
            AppIconView(bundleIdentifier: record.targetBundleIdentifier, size: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline)
                // In a narrow window the device gives way to the time of the edit.
                ViewThatFits(in: .horizontal) {
                    Text(subtitle())
                    if editedText != nil { Text(subtitle(includesSource: false)) }
                    Text(subtitle(includesSource: editedText == nil)).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        // Lines the icon's visible edge up with the text below.
        .padding(.leading, 20)
        .help("\(title)\n\(subtitle())")
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        guard let app = record.targetAppName, !app.isEmpty else { return "未记录应用" }
        return "粘贴到 \(app)"
    }

    private func subtitle(includesSource: Bool = true) -> String {
        var parts = [ReceivedTimeText.full(record.createdAt)]
        if includesSource, let source = record.sourceText(showsIdentity: showsSourceIdentity) { parts.append("来自 \(source)") }
        if let editedText { parts.append(editedText) }
        return parts.joined(separator: " · ")
    }

    /// Not `updatedAt` alone: a paste result changes it too.
    private var editedText: String? {
        guard record.detail == MacCarrierStore.editedDetail else { return nil }
        return "编辑于 \(ReceivedTimeText.edited(record.updatedAt, received: record.createdAt))"
    }
}

private struct EmptyHistoryView: View {
    @ObservedObject var receiver: CarrierV2Receiver

    var body: some View {
        if receiver.pairedDevices.isEmpty {
            ContentUnavailableView("连接手机", systemImage: "iphone", description: Text("在手机上打开 TypeCarrier，选择这台 Mac 并点“配对”。"))
        } else {
            ContentUnavailableView("还没有收到文字", systemImage: "tray", description: Text("从手机发送后，文字会保存在这里。"))
        }
    }
}

/// The app filter: a toolbar button whose menu lists the apps the records went to. Filled and
/// tinted while a filter is on, like Mail's filter button.
private struct ReceivedAppFilterMenu: View {
    let options: [ReceivedAppFilterOption]
    let filter: ReceivedAppFilter
    let onSelect: (ReceivedAppFilter) -> Void

    /// A number badge hides 0, which an app without a match shows.
    private func count(_ value: Int) -> Text { Text(verbatim: "\(value)") }

    var body: some View {
        Menu {
            Picker("按应用筛选", selection: Binding(get: { filter }, set: { onSelect($0) })) {
                Text("全部应用").badge(count(options.reduce(0) { $0 + $1.count })).tag(ReceivedAppFilter.all)
                Divider()
                ForEach(options.filter { $0.filter != .unrecorded }) { option in
                    Label {
                        Text(option.name)
                    } icon: {
                        if let icon = AppIconCache.menuIcon(for: option.bundleIdentifier) {
                            Image(nsImage: icon)
                        }
                    }
                    .badge(count(option.count))
                    .tag(option.filter)
                }
                if let unrecorded = options.first(where: { $0.filter == .unrecorded }) {
                    Divider()
                    Text("未记录应用").badge(count(unrecorded.count)).tag(ReceivedAppFilter.unrecorded)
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

/// Above the list while a filter is on: which app is shown, and a button to show all.
private struct ReceivedAppFilterBar: View {
    let option: ReceivedAppFilterOption
    let onClear: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            Text("只看").foregroundStyle(.secondary)
            if option.filter == .unrecorded {
                Text("未记录应用")
            } else {
                AppIconView(bundleIdentifier: option.bundleIdentifier, size: 14)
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
        .font(.callout)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
    }
}

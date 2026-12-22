import AppKit
import SwiftUI
import TypeCarrierCore

struct MainWindowView: View {
    @ObservedObject var coordinator: MacAppCoordinator
    @ObservedObject private var store: MacCarrierStore
    @ObservedObject private var editor: ReceivedRecordEditor
    @State private var selectedRecordID: UUID?
    /// Not remembered: a new window shows every app.
    @State private var appFilter: ReceivedAppFilter = .all
    @State private var measuredListWidth: CGFloat = 240
    @State private var recordSelectionRevision = 0
    @State private var pageSelectionRevision = 0

    init(coordinator: MacAppCoordinator) {
        self.coordinator = coordinator
        store = coordinator.store
        editor = coordinator.recordEditor
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 170, ideal: 180, max: 210)
        } detail: {
            content
                .navigationTitle(activePage.title)
        }
        .navigationSplitViewStyle(.balanced)
        .toolbar(removing: .sidebarToggle)
        .frame(minWidth: 740, idealWidth: 740, minHeight: 557, idealHeight: 557)
        .font(.system(size: 13))
        .onAppear {
            store.refreshAccessibilityStatus()
            ensureSelectedRecord()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            store.refreshAccessibilityStatus()
        }
        .sheet(item: Binding(
            get: { store.v2Receiver.pendingPairing },
            set: { if $0 == nil { store.v2Receiver.rejectPendingPairing() } }
        )) { pending in
            PairingRequestView(receiver: store.v2Receiver, pending: pending)
                .padding(20)
                .frame(width: 360)
        }
        .onChange(of: store.records) { _, _ in
            resetAppFilterIfGone()
            ensureSelectedRecord()
        }
        #if DEBUG
        // Screenshots of the paste-failed sample open it in the detail pane.
        .onChange(of: store.debugScenario) { _, scenario in
            if scenario == .pasteFailedRecord { selectedRecordID = store.receivedHistory.first?.id }
        }
        #endif
        .onChange(of: editor.recordID) { _, _ in
            coordinator.updateEditingCloseGuard()
            ensureSelectedRecord()
        }
    }

    private var activePage: MacManagementPage { coordinator.selectedPage ?? .received }
    private var visibleRecords: [CarrierRecord] {
        appFilter == .all ? store.receivedHistory : store.receivedHistory.filter(appFilter.matches)
    }
    private var selectedRecord: CarrierRecord? {
        visibleRecords.first { $0.id == selectedRecordID }
            ?? (editor.recordID == selectedRecordID ? editor.targetRecord : nil)
    }

    private var sidebar: some View {
        List(selection: Binding<ManagementSelection<MacManagementPage>?>(
            get: { ManagementSelection(value: (coordinator.selectedPage ?? .received).sidebarPage, revision: pageSelectionRevision) },
            set: { selection in
                coordinator.selectPage(selection?.value, onCancel: { pageSelectionRevision &+= 1 })
            }
        )) {
            Section {
                sidebarRow(.received)
                    .badge(store.receivedHistory.count)
                    .tag(ManagementSelection(value: MacManagementPage.received, revision: pageSelectionRevision))
                sidebarRow(.connections)
            }
            Section("设置") {
                sidebarRow(.receiving)
                sidebarRow(.diagnostics)
                sidebarRow(.about)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 4) {
            Label { Text("TypeCarrier") } icon: { Image(systemName: "waveform").font(.system(size: 14)) }
                .font(.system(size: 15, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
        }
    }

    private func sidebarRow(_ page: MacManagementPage) -> some View {
        HStack(spacing: 8) {
            Image(systemName: page.symbol)
                .font(.system(size: 16))
                .frame(width: 20)
            Text(page.title).font(.system(size: 13, weight: .regular))
            Spacer(minLength: 0)
            if page == .connections, store.receiverStatusSummary.overallHealth != .ok {
                StatusMark(ReceiverManagementPresentation(summary: store.receiverStatusSummary, accessibilityTrusted: true).level, size: 12)
            } else if page == .diagnostics, !store.accessibilityTrusted {
                StatusMark(.warning, size: 12)
            }
        }
        .padding(.vertical, 3)
        .tag(ManagementSelection(value: page, revision: pageSelectionRevision))
        .simultaneousGesture(TapGesture().onEnded {
            coordinator.selectPage(page, onCancel: { pageSelectionRevision &+= 1 })
        })
    }

    @ViewBuilder private var content: some View {
        switch activePage {
        case .received:
            GeometryReader { available in
            HSplitView {
                ReceivedRecordsListPane(records: visibleRecords,
                                        appFilterOptions: ReceivedAppFilterOption.options(for: store.receivedHistory),
                                        appFilter: appFilter,
                                        onSelectAppFilter: selectAppFilter,
                                        selectedRecordID: Binding(
                    get: { selectedRecordID },
                    set: { id in
                        // A pruned row must not dismiss its still-visible draft.
                        if id == nil, editor.recordID == selectedRecordID { return }
                        guard id != selectedRecordID else { return }
                        coordinator.resolveRecordEdits(onCancel: { recordSelectionRevision &+= 1 }) { selectedRecordID = id }
                    }
                ), store: store, editor: coordinator.recordEditor, selectionRevision: recordSelectionRevision, onDelete: coordinator.deleteConfirmedRecords)
                    .frame(minWidth: 220, idealWidth: 240, maxWidth: max(220, min(300, available.size.width - 288 - 1)))
                    .frame(maxHeight: .infinity)
                    .background(GeometryReader { listGeometry in
                        Color.clear
                            .onAppear { measuredListWidth = listGeometry.size.width }
                            .onChange(of: listGeometry.size.width) { _, width in
                                if measuredListWidth != width { measuredListWidth = width }
                            }
                    })
                if let selectedRecord {
                    ReceivedRecordDetail(record: selectedRecord, store: store, coordinator: coordinator,
                                         showsSourceIdentity: hasDuplicateSourceName(selectedRecord))
                        .id(selectedRecord.id)
                        .frame(width: max(288, available.size.width - measuredListWidth - 1))
                        .frame(maxHeight: .infinity)
                } else {
                    // HSplitView takes its height from its panes, so a pane that only
                    // fits its content (this one with no records) shrinks the whole split.
                    ContentUnavailableView("暂无接收文本", systemImage: "tray", description: Text("从手机发送后，文本会保存在这里。"))
                        .frame(width: max(288, available.size.width - measuredListWidth - 1))
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: available.size.width, height: available.size.height)
            }
            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
        case .connections:
            ReceiverStatusPage(store: store) { coordinator.selectPage(.diagnostics) }
        case .receiving:
            SettingsReceivingPage(store: store)
        case .diagnostics:
            SettingsDiagnosticsPage(store: store) { coordinator.selectPage(.functionTest) }
        case .functionTest:
            FunctionTestPage(store: store)
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        Button { coordinator.selectPage(.diagnostics) } label: { Label("诊断与测试", systemImage: "chevron.left") }
                    }
                }
        case .about:
            SettingsAboutPage()
        }
    }

    private func hasDuplicateSourceName(_ record: CarrierRecord) -> Bool {
        let identities = store.receivedHistory.filter { $0.sourceDeviceName == record.sourceDeviceName }.compactMap(\.sourceDeviceID)
        return Set(identities).count > 1
    }

    /// Keeps the selected record when the filter still shows it; otherwise selects the first one
    /// it shows, after any unsaved edit is resolved (cancelling keeps the old filter).
    private func selectAppFilter(_ filter: ReceivedAppFilter) {
        guard filter != appFilter else { return }
        let shown = filter == .all ? store.receivedHistory : store.receivedHistory.filter(filter.matches)
        if let selectedRecordID, shown.contains(where: { $0.id == selectedRecordID }) {
            appFilter = filter
            return
        }
        coordinator.resolveRecordEdits {
            appFilter = filter
            selectedRecordID = shown.first?.id
        }
    }

    /// Back to every app once the chosen app has no records left, or only one app remains
    /// (the menu is hidden then, so the filter could not be cleared).
    private func resetAppFilterIfGone() {
        guard appFilter != .all else { return }
        let options = ReceivedAppFilterOption.options(for: store.receivedHistory)
        if options.count < 2 || !options.contains(where: { $0.filter == appFilter }) {
            appFilter = .all
        }
    }

    private func ensureSelectedRecord() {
        guard selectedRecord == nil else { return }
        let nextID = visibleRecords.first?.id
        guard selectedRecordID != nextID else { return }
        coordinator.resolveRecordEdits { selectedRecordID = nextID }
    }
}

/// Reapply a rejected native List selection without rebuilding rows or their scroll position.
struct ManagementSelection<Value: Hashable>: Hashable {
    let value: Value
    let revision: Int
}

/// A constrained native management page; padding scrolls with the content.
struct MacManagementForm<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        Form { content }
            .formStyle(.grouped)
            .frame(maxWidth: 600)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}


struct MacManagementPageContent<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) { content }
                .frame(maxWidth: 552, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 30)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .top)
        }
    }
}

struct MacManagementGroup<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct MacManagementHeader: View {
    let title: String
    let detail: String
    let symbol: String
    var tint: Color = .secondary
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 22)).foregroundStyle(tint).frame(width: 22)
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.system(size: 20, weight: .semibold))
                Text(detail).font(.system(size: 13)).foregroundStyle(.secondary)
                    .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct MacManagementActionRow: View {
    let title: String
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 15)).frame(width: 18)
                Text(title)
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

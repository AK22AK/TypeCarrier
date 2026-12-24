import AppKit
import SwiftUI
import TypeCarrierCore

/// The received history: the list on the left, the selected text or another page on the right.
struct MainWindowView: View {
    let coordinator: MacAppCoordinator
    @ObservedObject private var history: ReceivedHistoryModel

    init(coordinator: MacAppCoordinator) {
        self.coordinator = coordinator
        history = coordinator.history
    }

    var body: some View {
        NavigationSplitView {
            // The bar is below the list, not over it, so no text shows through.
            VStack(spacing: 0) {
                ReceivedRecordsList(history: history, coordinator: coordinator)
                Divider()
                SidebarBottomBar(
                    receiver: coordinator.store.v2Receiver,
                    page: history.page,
                    onShow: history.show
                )
            }
                .toolbar(removing: .sidebarToggle)
                // Outermost, or the split view does not see it.
                .navigationSplitViewColumnWidth(min: 230, ideal: 270, max: 380)
        } detail: {
            detail
                // Keeps scrolling pages from reaching under the toolbar. The system then draws the
                // line below it on every page, not only once a page has scrolled.
                .padding(.top, 1)
                .navigationSplitViewColumnWidth(min: 340, ideal: 490)
        }
        .navigationTitle("TypeCarrier")
        .toolbar(removing: .title)
        .frame(minWidth: 600, minHeight: 380)
        .background(WindowReporter { [coordinator] window in coordinator.windowDidAppear(window) })
        .onAppear { coordinator.store.refreshAccessibilityStatus() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            coordinator.store.refreshAccessibilityStatus()
        }
    }

    @ViewBuilder private var detail: some View {
        switch history.page {
        case .records:
            ReceivedRecordDetail(history: history, coordinator: coordinator)
        case .connections:
            ConnectionsPage(store: coordinator.store, receiver: coordinator.store.v2Receiver)
                .toolbar {
                    PageTitle("连接")
                }
        case .general, .diagnostics, .about:
            SettingsPages(history: history, store: coordinator.store)
        }
    }
}

/// A page's name at the start of the toolbar, where a record shows its app and time.
struct PageTitle: ToolbarContent {
    private let title: String

    init(_ title: String) { self.title = title }

    var body: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Text(title)
                .font(.title3.weight(.semibold))
                .fixedSize()
                .padding(.leading, 22)
                .accessibilityAddTraits(.isHeader)
        }
        .sharedBackgroundVisibility(.hidden)
    }
}

/// One line above the bottom bar, only while receiving or pasting needs attention.
struct ReceiverIssueBar: View {
    @ObservedObject var store: MacCarrierStore
    let action: () -> Void

    var body: some View {
        let presentation = ReceiverManagementPresentation(summary: store.receiverStatusSummary, accessibilityTrusted: store.accessibilityTrusted)
        if let title = presentation.issueTitle {
            Button(action: action) {
                HStack(spacing: 7) {
                    StatusMark(presentation.level, size: 13)
                    Text(title).lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                }
                .font(.callout)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(presentation.level.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
    }
}

/// Always under the list: the connections page with how many devices are connected, and the settings button.
struct SidebarBottomBar: View {
    @ObservedObject var receiver: CarrierV2Receiver
    let page: MainPage
    let onShow: (MainPage) -> Void

    var body: some View {
        let count = receiver.connectedDeviceIDs.count
        HStack(spacing: 4) {
            Button { onShow(.connections) } label: {
                HStack(spacing: 8) {
                    Image(systemName: "iphone").frame(width: 18)
                    HStack(spacing: 5) {
                        Text(count == 0 ? "未连接设备" : "\(count) 台设备已连接").monospacedDigit().lineLimit(1)
                        if count > 0 { StatusMark(.ok, size: 12) }
                    }
                    Spacer(minLength: 0)
                }
            }
            .buttonStyle(SidebarBarButtonStyle(isSelected: page == .connections))
            .help("设备和本机信息")
            .accessibilityAddTraits(page == .connections ? .isSelected : [])
            .accessibilityIdentifier("showConnections")
            Button { onShow(.general) } label: {
                Image(systemName: "gearshape").frame(width: 18)
            }
            .buttonStyle(SidebarBarButtonStyle(isSelected: showsSettings))
            .help("设置")
            .accessibilityLabel("设置")
            .accessibilityAddTraits(showsSettings ? .isSelected : [])
            .accessibilityIdentifier("openSettings")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
    }

    private var showsSettings: Bool { MainPage.settings.contains(page) }
}

/// Looks like a sidebar row: grey while hovered or pressed, a little darker while selected.
private struct SidebarBarButtonStyle: ButtonStyle {
    let isSelected: Bool
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isSelected ? .primary : .secondary)
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(.primary.opacity(isSelected || configuration.isPressed ? 0.1 : isHovered ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
    }
}

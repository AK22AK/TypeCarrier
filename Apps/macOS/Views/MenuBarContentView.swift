import SwiftUI
import TypeCarrierCore

struct MenuBarContentView: View {
    let coordinator: MacAppCoordinator
    @ObservedObject private var store: MacCarrierStore

    init(coordinator: MacAppCoordinator) {
        self.coordinator = coordinator
        store = coordinator.store
    }

    private var presentation: ReceiverManagementPresentation {
        .init(summary: store.receiverStatusSummary, accessibilityTrusted: store.accessibilityTrusted)
    }

    var body: some View {
        Button("打开 TypeCarrier") { coordinator.showMainWindow() }
            .keyboardShortcut("t", modifiers: [.command, .option])
        Button("复制最近一条") { coordinator.copyLatestRecord() }
            .disabled(store.receivedHistory.isEmpty)
        Divider()
        if let issue = presentation.issueTitle {
            Button { coordinator.show(.diagnostics) } label: {
                Label(issue, systemImage: presentation.level.symbolName ?? "exclamationmark.circle.fill")
            }
            Divider()
        }
        let devices = store.receiverStatusSummary.connectedDevices
        if devices.isEmpty {
            Text("没有已连接的设备")
        } else {
            Section("已连接") {
                ForEach(Array(devices.enumerated()), id: \.offset) { _, device in
                    Button { coordinator.show(.connections) } label: {
                        Label(device.name, systemImage: device.platform == .apple ? "iphone" : "apps.iphone")
                    }
                }
            }
        }
        Divider()
        Button("设置…") { coordinator.show(.general) }
            .keyboardShortcut(",")
        Button("退出 TypeCarrier") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q")
            .onAppear { store.refreshAccessibilityStatus() }
    }
}

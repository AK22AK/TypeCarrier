import SwiftUI
import TypeCarrierCore

struct SettingsDiagnosticsPage: View {
    @ObservedObject var store: MacCarrierStore
    @State private var showsFunctionTest = false
    @State private var showsRecentEvents = false
    @State private var showsRecovery = false
    /// Loaded when the section opens rather than on every render: the log is read from disk.
    @State private var recentEvents: [SettingsDiagnosticEvent] = []

    var body: some View {
        Form {
            Section {
                ForEach(selfCheckFindings) { SettingsSelfCheckFindingRow(finding: $0) }
                if !store.accessibilityTrusted {
                    HStack {
                        Spacer()
                        Button("授权辅助功能…") { store.requestAccessibilityAccess() }
                    }
                }
            }
            Section {
                LabeledContent("功能测试") { Button("打开…") { showsFunctionTest = true } }
                DeliveryTargetPanelToggleRow()
            }
            Section {
                LabeledContent {
                    Button("导出…") { store.exportConnectionDiagnosticsToFinder() }
                } label: {
                    Text("诊断日志")
                    if let error = store.lastDiagnosticExportErrorMessage {
                        Text(error).foregroundStyle(StatusLevel.error.color)
                    }
                }
                DisclosureGroup("最近事件", isExpanded: $showsRecentEvents) {
                    if recentEvents.isEmpty {
                        Text("暂无事件").foregroundStyle(.secondary)
                    } else {
                        ForEach(recentEvents) { DiagnosticEventListRow(event: $0) }
                    }
                }
                .onChange(of: showsRecentEvents) { _, isExpanded in
                    if isExpanded { reloadRecentEvents() }
                }
            }
            Section {
                DisclosureGroup("恢复操作", isExpanded: $showsRecovery) {
                    LabeledContent {
                        Button("重启") { store.restartFromUserAction() }
                    } label: {
                        Text("重启接收器")
                        Text("会中断当前连接，手机会自动重连。")
                    }
                    LabeledContent("辅助功能设置") { Button("打开…") { store.openAccessibilitySettings() } }
                    LabeledContent {
                        Button("重置") { store.resetAccessibilityAuthorization() }
                    } label: {
                        Text("重置辅助功能授权")
                        Text(store.lastAccessibilityResetMessage ?? "把 TypeCarrier 从系统的辅助功能列表中移除，再重新授权。")
                    }
                    LabeledContent {
                        Button("显示") { store.revealCurrentApplicationInFinder() }
                    } label: {
                        Text("在访达中显示 TypeCarrier")
                        Text("辅助功能列表里没有它时，用“+”手动添加。")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { store.runManualDiagnostics() }
        .sheet(isPresented: $showsFunctionTest) { FunctionTestPage(store: store) }
    }

    private var selfCheckFindings: [SelfCheckFinding] {
        ConnectionSelfCheck.findings(
            receiverSummary: store.receiverStatusSummary,
            accessibilityTrusted: store.accessibilityTrusted
        )
        // A stopped endpoint with no reported error is not a ready receiver.
        // The menu and main window say so; retain other findings.
        .filter { store.receiverStatusSummary.hasUsableEndpoint || $0.id != "receiver.waiting" }
    }

    private func reloadRecentEvents() {
        recentEvents = store.recentConnectionDiagnosticLogEntries(limit: 50).enumerated().map { offset, entry in
            SettingsDiagnosticEvent(id: offset, timestamp: entry.timestamp, name: entry.name, message: entry.message, summary: entry.compactDiagnosticSummary)
        }
    }
}

private struct SettingsSelfCheckFindingRow: View {
    let finding: SelfCheckFinding

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: finding.severity.symbolName)
                .foregroundStyle(finding.severity.statusLevel.color)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(finding.title.localizedDiagnosticMessageText)
                // A passed check needs no explanation.
                if finding.severity != .ok {
                    Text(finding.detail.localizedDiagnosticMessageText)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct SettingsDiagnosticEvent: Identifiable {
    let id: Int
    let timestamp: Date
    let name: String
    let message: String
    let summary: String
}

private struct DiagnosticEventListRow: View {
    let event: SettingsDiagnosticEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(event.name).font(.caption.weight(.medium))
            Text(event.summary).font(.caption2).foregroundStyle(.tertiary)
            Text("\(event.timestamp.formatted(date: .omitted, time: .standard)) \(event.message)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .textSelection(.enabled)
    }
}

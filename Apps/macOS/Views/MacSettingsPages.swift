import AppKit
import SwiftUI
import TypeCarrierCore

struct SettingsReceivingPage: View {
    @ObservedObject var store: MacCarrierStore

    @State private var editingName = false

    var body: some View {
        MacManagementForm {
            Section {
                LabeledContent {
                    Button("编辑…") { editingName = true }
                } label: {
                    Text(store.receiverDisplayName)
                        .textSelection(.enabled)
                        .lineLimit(2)
                        .accessibilityIdentifier("receiverEffectiveName")
                }
            } header: {
                Text("本机名称")
            } footer: {
                Text(store.customReceiverDisplayName.isEmpty && store.systemReceiverDisplayNameIsTruncated
                     ? CarrierCopy.Shared.deviceNameSystemNameTruncated
                     : CarrierCopy.Shared.deviceNameFooter)
            }
            .sheet(isPresented: $editingName) {
                MacDeviceNameEditor(
                    effectiveName: store.receiverDisplayName,
                    customName: store.customReceiverDisplayName,
                    systemName: store.systemReceiverDisplayName,
                    onSave: store.setCustomReceiverDisplayName
                )
            }
            Section {
                Toggle("恢复原剪贴板", isOn: Binding(
                    get: { store.restoresClipboardAfterAutomaticPaste },
                    set: { store.setRestoresClipboardAfterAutomaticPaste($0) }
                ))
            } header: { Text("自动粘贴") } footer: {
                Text("开启后，自动粘贴完成会把剪贴板恢复成原来的内容。收到的文字可以在接收历史里再复制。")
            }
            Section {
                Toggle("增强检测", isOn: Binding(
                    get: { store.usesEnhancedDetection },
                    set: { store.setUsesEnhancedDetection($0) }
                ))
            } header: { Text("输入状态感知（实验功能）") } footer: {
                Text("手机打开「输入状态感知」后，这台 Mac 会告诉它光标是否在输入框。大多数应用不用开增强检测；开启后 Chrome、ChatGPT 等应用也能判断，但会让它们多占内存，关闭后要退出重开这些应用才恢复。")
            }
        }
    }
}

/// Edits this device's name: the same fields and actions as the iOS and Android editors. The field
/// starts with the name in use. "使用系统名称" (only while a custom name is set) only fills the field;
/// like any edit, it takes effect on 保存, and 取消 keeps the old name.
private struct MacDeviceNameEditor: View {
    let effectiveName: String
    let customName: String
    let systemName: String
    let onSave: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var editor = DeviceNameEditState()
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("本机名称").font(.headline)
            VStack(alignment: .leading, spacing: 6) {
                TextField(systemName, text: $editor.draft)
                    .textFieldStyle(.roundedBorder)
                    .focused($isFocused)
                    .onSubmit(save)
                    .accessibilityLabel("本机名称")
                    .accessibilityIdentifier("receiverNameDraft")
                Text(CarrierCopy.Shared.deviceNameLengthHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if !customName.isEmpty {
                    Text("系统名称：\(systemName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            // Mac dialogs keep the buttons that close the sheet at the trailing end; a helper that only
            // changes the field sits at the leading end of the same row.
            HStack {
                if !customName.isEmpty {
                    Button("使用系统名称") {
                        editor.selectSystemName(systemName)
                    }
                    .disabled(editor.pendingSource == .system)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("保存", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!editor.canSave)
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear {
            editor.begin(effectiveName: effectiveName, hasCustomName: !customName.isEmpty)
            isFocused = true
        }
    }

    private func save() {
        guard let name = editor.savedName() else { return }
        onSave(name)
        dismiss()
    }
}

struct SettingsDiagnosticsPage: View {
    @ObservedObject var store: MacCarrierStore
    let showFunctionTest: () -> Void
    @State private var showsRecentEvents = false
    @State private var showsRecovery = false
    /// Loaded when the section opens rather than on every render: the log is read from disk.
    @State private var recentEvents: [SettingsDiagnosticEvent] = []

    private var presentation: ReceiverManagementPresentation {
        .init(summary: store.receiverStatusSummary, accessibilityTrusted: store.accessibilityTrusted)
    }

    var body: some View {
        MacManagementPageContent {
            MacManagementHeader(title: diagnosticTitle,
                                detail: "出现连接或粘贴问题时，可以在这里检查。",
                                symbol: "stethoscope", tint: presentation.level.color)
                .padding(.bottom, 4)
            MacManagementGroup {
                ForEach(Array(selfCheckFindings.enumerated()), id: \.element.id) { index, finding in
                    if index > 0 { Divider().padding(.horizontal, 16) }
                    SettingsSelfCheckFindingRow(finding: finding).padding(16)
                }
                if !store.accessibilityTrusted {
                    Divider().padding(.horizontal, 16)
                    MacManagementActionRow(title: "授权辅助功能", symbol: "lock.open") { store.requestAccessibilityAccess() }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("检查与反馈").font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                MacManagementGroup {
                    MacManagementActionRow(title: "功能测试", symbol: "checkmark.seal", action: showFunctionTest)
                    Divider().padding(.horizontal, 16)
                    DeliveryTargetPanelToggleRow()
                    Divider().padding(.horizontal, 16)
                    MacManagementActionRow(title: "导出诊断", symbol: "square.and.arrow.up") { store.exportConnectionDiagnosticsToFinder() }
                }
                if let error = store.lastDiagnosticExportErrorMessage { Text(error).font(.system(size: 12)).foregroundStyle(StatusLevel.error.color) }
                else if let url = store.lastDiagnosticExportURL {
                    Text("最近导出：\(url.path)").font(.system(size: 12)).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            DisclosureGroup(isExpanded: $showsRecentEvents) {
                MacManagementGroup {
                    if recentEvents.isEmpty { Text("暂无事件").foregroundStyle(.secondary).padding(16) }
                    else {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(recentEvents) { event in DiagnosticEventListRow(event: event) }
                        }.padding(16)
                    }
                }.padding(.top, 10)
            } label: { Text("最近事件").foregroundStyle(.secondary) }
            .onChange(of: showsRecentEvents) { _, isExpanded in
                if isExpanded { reloadRecentEvents() }
            }
            DisclosureGroup(isExpanded: $showsRecovery) {
                MacManagementGroup {
                    VStack(alignment: .leading, spacing: 12) {
                        Button("重启接收器") { store.restartFromUserAction() }
                        Text("会中断当前连接，手机可能需要重新连接。")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                        AccessibilityRecoveryActions(store: store)
                    }.padding(16)
                }.padding(.top, 10)
            } label: { Text("高级恢复操作").foregroundStyle(.secondary) }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("运行自检", systemImage: "stethoscope") { store.runManualDiagnostics() }
            }
        }
    }

    private var diagnosticTitle: String {
        if !presentation.canReceive { return "接收服务需要处理" }
        if presentation.summary.overallHealth != .ok { return "部分入口异常" }
        return store.accessibilityTrusted ? "接收器运行正常" : "自动粘贴需要授权"
    }

    private var selfCheckFindings: [SelfCheckFinding] {
        ConnectionSelfCheck.findings(
            receiverSummary: store.receiverStatusSummary,
            accessibilityTrusted: store.accessibilityTrusted
        )
        // A stopped endpoint with no reported error is not a ready receiver.
        // The service summary above provides its next step; retain other findings.
        .filter { store.receiverStatusSummary.hasUsableEndpoint || $0.id != "receiver.waiting" }
    }

    private func reloadRecentEvents() {
        recentEvents = store.recentConnectionDiagnosticLogEntries(limit: 50).enumerated().map { offset, entry in
            SettingsDiagnosticEvent(
                id: offset,
                timestamp: entry.timestamp,
                name: entry.name,
                message: entry.message,
                summary: entry.compactDiagnosticSummary
            )
        }
    }


}

private struct SettingsSelfCheckFindingRow: View {
    let finding: SelfCheckFinding
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: finding.systemImageName).font(.system(size: 16)).foregroundStyle(finding.tint)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 4) {
                Text(finding.title.localizedDiagnosticMessageText).font(.system(size: 13, weight: .medium))
                Text(finding.detail.localizedDiagnosticMessageText).font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let actionTitle = finding.actionTitle {
                    Text(actionTitle.localizedDiagnosticMessageText).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct AccessibilityRecoveryActions: View {
    @ObservedObject var store: MacCarrierStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    store.openAccessibilitySettings()
                } label: {
                    Label("打开辅助功能设置", systemImage: "gearshape")
                }
                .buttonStyle(.bordered)

                Button {
                    store.resetAccessibilityAuthorization()
                } label: {
                    Label("重置辅助功能授权", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)

                Button {
                    store.revealCurrentApplicationInFinder()
                } label: {
                    Label("显示当前 App", systemImage: "app.dashed")
                }
                .buttonStyle(.bordered)
            }

            Text("授权后返回 TypeCarrier 会自动刷新；也可以点顶部“运行自检”立即检查。重置会把 TypeCarrier 从辅助功能列表中移除；如果列表里找不到它，点击“显示当前 App”，再用系统设置左下角 + 添加该 app。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let message = store.lastAccessibilityResetMessage {
                Text(message)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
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
            Text(event.name)
                .font(.caption.weight(.semibold))

            Text(event.summary)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .textSelection(.enabled)

            Text("\(event.timestamp.formatted(date: .omitted, time: .standard)) \(event.message)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding(.vertical, 2)
    }
}

private extension SelfCheckFinding {
    var requiresAttention: Bool {
        severity == .warning || severity == .blocking
    }

    var systemImageName: String { severity.symbolName }
    var tint: Color { severity.statusLevel.color }
}

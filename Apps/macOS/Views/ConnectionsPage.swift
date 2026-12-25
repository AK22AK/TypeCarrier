import Network
import SwiftUI
import TypeCarrierCore

/// Connections in one place: every paired phone on one line, like the Bluetooth list in System
/// Settings, then this Mac's name and address.
struct ConnectionsPage: View {
    @ObservedObject var store: MacCarrierStore
    @ObservedObject var receiver: CarrierV2Receiver
    @State private var deviceToRemove: CarrierV2PairedDevice?
    @State private var editingName = false
    /// Read when the page opens or the network changes, not on every render.
    @State private var addresses: [(address: String, isVPN: Bool)] = []

    var body: some View {
        Form {
            Section {
                ForEach(devices) { device in
                    row(device, isConnected: receiver.connectedDeviceIDs.contains(device.deviceID))
                }
                if devices.isEmpty {
                    Text("还没有配对的设备").foregroundStyle(.secondary)
                }
            } header: {
                Text("设备")
            } footer: {
                SettingsFooter("添加设备：在手机的 TypeCarrier 里选择这台 Mac，点“配对”。")
            }
            Section {
                LabeledContent {
                    HStack(spacing: 10) {
                        Text(store.receiverDisplayName)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .accessibilityIdentifier("receiverEffectiveName")
                        Button("编辑…") { editingName = true }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text("名称")
                        InfoButton(subject: "名称", text: nameNote)
                    }
                }
                if addresses.isEmpty {
                    LabeledContent("地址", value: "未连接局域网")
                }
                ForEach(addresses, id: \.address) { item in
                    LabeledContent(item.isVPN ? "VPN 地址" : "地址") {
                        Text(item.address).monospacedDigit().textSelection(.enabled)
                    }
                }
                LabeledContent("端口") {
                    Text(receiver.manualConnectionPort).monospacedDigit().textSelection(.enabled)
                }
            } header: {
                // The phones' "手动添加设备" page refers to this section by name.
                Text("本机")
            } footer: {
                SettingsFooter("手机找不到这台 Mac 时，在手机上点“手动添加设备”，填写地址和端口。")
            }
        }
        .formStyle(.grouped)
        .task {
            // Reports the current network at once, then every change.
            for await _ in NWPathMonitor() { addresses = receiver.manualConnectionAddresses }
        }
        .sheet(isPresented: $editingName) {
            MacDeviceNameEditor(
                effectiveName: store.receiverDisplayName,
                customName: store.customReceiverDisplayName,
                systemName: store.systemReceiverDisplayName,
                onSave: store.setCustomReceiverDisplayName
            )
        }
        .confirmationDialog(
            "移除“\(deviceToRemove?.deviceName ?? "")”？",
            isPresented: Binding(get: { deviceToRemove != nil }, set: { if !$0 { deviceToRemove = nil } }),
            presenting: deviceToRemove
        ) { device in
            Button("移除", role: .destructive) { receiver.unpair(deviceID: device.deviceID) }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("移除后需要重新配对才能连接。")
        }
    }

    private var nameNote: String {
        store.customReceiverDisplayName.isEmpty && store.systemReceiverDisplayNameIsTruncated
            ? CarrierCopy.Shared.deviceNameSystemNameTruncated
            : CarrierCopy.Shared.deviceNameFooter
    }

    /// Connected ones first, then by last connection.
    private var devices: [CarrierV2PairedDevice] {
        receiver.pairedDevices.sorted {
            let lhs = receiver.connectedDeviceIDs.contains($0.deviceID), rhs = receiver.connectedDeviceIDs.contains($1.deviceID)
            return lhs != rhs ? lhs : ($0.lastConnectedAt ?? .distantPast) > ($1.lastConnectedAt ?? .distantPast)
        }
    }

    private func row(_ device: CarrierV2PairedDevice, isConnected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: device.platform == .android ? "apps.iphone" : "iphone")
                .font(.system(size: 17, weight: .light))
                .foregroundStyle(isConnected ? .primary : .secondary)
                .frame(width: 20)
            Text(device.deviceName).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 12)
            HStack(spacing: 5) {
                if isConnected { StatusMark(.ok, size: 12) }
                Text(isConnected ? "已连接" : Self.lastSeenText(device)).foregroundStyle(.secondary)
            }
            Menu {
                Button("移除…", role: .destructive) { deviceToRemove = device }
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("\(device.deviceName) 的更多操作")
        }
    }

    private static func lastSeenText(_ device: CarrierV2PairedDevice) -> String {
        guard let date = device.lastConnectedAt else { return "尚未连接" }
        // The app is Chinese only; without a locale this follows the system language.
        return date.formatted(.relative(presentation: .named).locale(Locale(identifier: "zh_CN")))
    }
}

/// A note about one row, beside its label; a section's footer is only for notes about the section.
private struct InfoButton: View {
    let subject: String
    let text: String
    @State private var isShown = false

    var body: some View {
        Button { isShown.toggle() } label: {
            Image(systemName: "info.circle")
                .foregroundStyle(.secondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(text)
        .accessibilityLabel("\(subject)的说明")
        .popover(isPresented: $isShown, arrowEdge: .bottom) {
            Text(text)
                .font(.callout)
                .frame(maxWidth: 260, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
        }
    }
}

import SwiftUI
import TypeCarrierCore

/// The connections page, the same on Android: paired computers with their connection status;
/// computers nearby that can be paired, only while there are any; adding a computer by address;
/// and this phone's name, in a "本机" section like the Mac's connections page.
struct MacPairingView: View {
    @ObservedObject var store: ComposerStore
    @ObservedObject var client: CarrierV2Client
    @State private var managedDevice: CarrierV2PairedDevice?
    /// Removing deletes the pairing, unlike disconnecting, so it waits for a confirmation.
    @State private var removalCandidate: CarrierV2PairedDevice?
    @State private var showsManualAdd = false
    @State private var manualHost = ""
    @State private var manualPort = "17642"

    var body: some View {
        List {
            if case .failed(let message) = client.pairing {
                // A failed pairing reads like the composer's warning note, with no button: it
                // clears when the person pairs again or leaves the page.
                Section {
                    StatusNote(message, level: .warning)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            } else if let pairing = client.pairing {
                Section {
                    pairingStatus(pairing)
                }
            }

            if !client.pairedReceivers.isEmpty {
                Section("我的设备") {
                    ForEach(client.pairedReceivers) { device in
                        pairedRow(device)
                    }
                }
            }

            // New computers only matter when there are some, or when nothing is paired yet.
            if !store.nearbyUnpairedMacs.isEmpty || client.pairedReceivers.isEmpty {
                Section {
                    if store.nearbyUnpairedMacs.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("正在查找附近的设备…").foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(store.nearbyUnpairedMacs) { receiver in
                            nearbyRow(receiver)
                        }
                    }
                } header: {
                    Text("可配对的设备")
                } footer: {
                    Text("确保设备上的 TypeCarrier 已打开。点“配对”后，设备上会弹出请求，核对数字后点“允许”。")
                }
            }

            if !store.hiddenNearbyMacs.isEmpty {
                Section {
                    DisclosureGroup(CarrierCopy.Sender.nearbyHiddenTitle) {
                        ForEach(store.hiddenNearbyMacs) { hidden in
                            HStack {
                                Text(hidden.name)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                                Button(CarrierCopy.Sender.nearbyUnhide) { store.unhideNearbyMac(id: hidden.id) }
                                    .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }

            Section {
                Button { showsManualAdd = true } label: {
                    Text("手动添加设备").frame(maxWidth: .infinity)
                }
                    .disabled(client.pairing.map(Self.isInProgress) ?? false)
            }

            Section {
                NavigationLink {
                    DeviceNameEditorView(
                        effectiveName: store.senderDisplayName,
                        customName: store.customSenderDisplayName,
                        systemName: store.systemSenderDisplayName,
                        onSave: store.setCustomSenderDisplayName
                    )
                } label: {
                    LabeledContent("名称") {
                        Text(store.senderDisplayName)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .accessibilityIdentifier("senderEffectiveName")
                    }
                }
                .disabled(store.sendState == .sending)
            } header: {
                Text("本机")
            } footer: {
                Text(deviceNameFooter)
            }
        }
        .softTopScrollEdge()
        .navigationTitle("连接")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            managedDevice?.deviceName ?? "",
            isPresented: Binding(get: { managedDevice != nil }, set: { if !$0 { managedDevice = nil } }),
            titleVisibility: .visible,
            presenting: managedDevice
        ) { device in
            if isDisconnected(device) {
                Button("连接") { client.reconnect(deviceID: device.deviceID) }
            } else {
                Button(disconnectTitle(device)) { client.disconnect(deviceID: device.deviceID) }
            }
            Button("移除", role: .destructive) { removalCandidate = device }
        }
        .alert(
            "移除 \(removalCandidate?.deviceName ?? "")？",
            isPresented: Binding(get: { removalCandidate != nil }, set: { if !$0 { removalCandidate = nil } }),
            presenting: removalCandidate
        ) { device in
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) { client.unpair(deviceID: device.deviceID) }
        } message: { _ in
            Text("移除后需要重新配对才能连接。")
        }
        .alert("手动添加设备", isPresented: $showsManualAdd) {
            TextField("地址", text: $manualHost)
                .keyboardType(.numbersAndPunctuation)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TextField("端口", text: $manualPort)
                .keyboardType(.numberPad)
            Button("取消", role: .cancel) {}
            Button("连接") {
                client.pair(host: manualHost, port: UInt16(manualPort) ?? 0)
            }
            .disabled(manualHost.trimmingCharacters(in: .whitespaces).isEmpty)
        } message: {
            Text("附近找不到设备时，输入电脑端 TypeCarrier“本机”里的地址和端口。")
        }
        // Keep searching while the list is open, and search again if the last search timed out.
        .onAppear { client.beginSearchHold() }
        // Listed here is seen: no dot for these on the home screen.
        .onChange(of: store.newNearbyMacs, initial: true) { store.acknowledgeNearbyMacs() }
        .onDisappear {
            client.endSearchHold()
            if case .failed = client.pairing { client.dismissPairingResult() }
        }
    }

    private var deviceNameFooter: String {
        guard store.customSenderDisplayName.isEmpty else { return CarrierCopy.Shared.deviceNameFooter }
        if store.systemDeviceNameIsTruncated { return CarrierCopy.Shared.deviceNameSystemNameTruncated }
        if store.systemDeviceNameIsGeneric { return CarrierCopy.Shared.deviceNameGenericSystemName }
        return CarrierCopy.Shared.deviceNameFooter
    }

    /// A computer that can be paired. Tapping the row pairs; "⋯" stops showing it anywhere.
    private func nearbyRow(_ receiver: CarrierV2DiscoveredReceiver) -> some View {
        HStack(spacing: 14) {
            Button {
                client.pair(with: receiver)
            } label: {
                HStack {
                    // A plain color: `.primary` inside a borderless button is the tint.
                    Label {
                        Text(receiver.name).foregroundStyle(Color.primary)
                    } icon: {
                        Image(systemName: "desktopcomputer").foregroundStyle(.tint)
                    }
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Text(CarrierCopy.Sender.nearbyPair).foregroundStyle(.tint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(client.pairing.map(Self.isInProgress) ?? false)

            Menu {
                Button(CarrierCopy.Sender.nearbyHide, systemImage: "eye.slash") { store.hideNearbyMac(receiver) }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(Color.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("更多，\(receiver.name)")
        }
    }

    /// A paired computer. Its status mark is the header's; tap or swipe to manage it.
    private func pairedRow(_ device: CarrierV2PairedDevice) -> some View {
        let disconnected = isDisconnected(device)
        let status = rowStatus(device)
        return Button {
            managedDevice = device
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "desktopcomputer")
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.deviceName)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if disconnected {
                        Text("已断开")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                ConnectionStatusIndicator(status: status)
                    .id(status)
            }
        }
        .accessibilityValue(accessibilityStatus(status, disconnected: disconnected))
        .swipeActions {
            // Not role .destructive: that would animate the row away before the confirmation.
            Button("移除") { removalCandidate = device }
                .tint(.red)
            if disconnected {
                Button("连接") { client.reconnect(deviceID: device.deviceID) }
                    .tint(.accentColor)
            } else {
                Button(disconnectTitle(device)) { client.disconnect(deviceID: device.deviceID) }
                    .tint(.gray)
            }
        }
    }

    private func isDisconnected(_ device: CarrierV2PairedDevice) -> Bool {
        client.disconnectedReceiverIDs.contains(device.deviceID)
    }

    /// Disconnecting also stops connecting automatically; say only that when it isn't connected now.
    private func disconnectTitle(_ device: CarrierV2PairedDevice) -> String {
        rowStatus(device) == .connected ? "断开" : "不再自动连接"
    }

    private func rowStatus(_ device: CarrierV2PairedDevice) -> ComposerStore.ConnectionStatus {
        let peerID = CarrierV2Client.peerID(forDeviceID: device.deviceID)
        if client.connectedPeers.contains(where: { $0.id == peerID }) { return .connected }
        if client.connectingPeers.contains(where: { $0.id == peerID }) { return .connecting }
        return .idle
    }

    private func accessibilityStatus(_ status: ComposerStore.ConnectionStatus, disconnected: Bool) -> String {
        if disconnected { return "已断开" }
        switch status {
        case .connected: return "已连接"
        case .connecting: return "正在连接"
        default: return "未连接"
        }
    }

    @ViewBuilder
    private func pairingStatus(_ pairing: CarrierV2PairingState) -> some View {
        switch pairing {
        case .connecting(let name):
            HStack(spacing: 10) {
                ProgressView()
                Text("正在连接 \(name)…")
                Spacer()
                Button("取消") { client.cancelPairing() }.buttonStyle(.borderless)
            }
        case .comparing(let code, let name):
            VStack(alignment: .leading, spacing: 12) {
                Text("在 \(name) 上核对这个数字").font(.headline)
                Text(code)
                    .font(.system(size: 40, weight: .semibold, design: .monospaced))
                    .accessibilityLabel(code.map(String.init).joined(separator: " "))
                Text("设备上显示的数字一致时，在设备上点“允许”完成配对。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("取消") { client.cancelPairing() }.buttonStyle(.borderless)
            }
            .padding(.vertical, 6)
        case .failed:
            EmptyView()
        }
    }

    private static func isInProgress(_ pairing: CarrierV2PairingState) -> Bool {
        if case .failed = pairing { return false }
        return true
    }
}

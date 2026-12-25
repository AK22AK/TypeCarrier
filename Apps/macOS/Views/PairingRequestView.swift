import SwiftUI
import TypeCarrierCore

/// The window for a phone's pairing request; closing it rejects.
struct PairingRequestWindow: View {
    @ObservedObject var receiver: CarrierV2Receiver
    #if DEBUG
    @ObservedObject private var sample = DebugPairingSample.shared
    #endif

    var body: some View {
        content
            .frame(width: 320)
            .onDisappear { receiver.rejectPendingPairing() }
    }

    @ViewBuilder private var content: some View {
        if let pending = receiver.pendingPairing {
            PairingRequestView(
                deviceName: pending.deviceName, code: pending.code, isAndroid: pending.platform == .android,
                onAllow: receiver.confirmPendingPairing, onReject: receiver.rejectPendingPairing
            )
            .id(pending.id)
        } else {
            #if DEBUG
            if sample.isShown {
                PairingRequestView(deviceName: "iPhone", code: "4827", isAndroid: false, onAllow: {}, onReject: {})
            }
            #endif
        }
    }
}

/// A phone's pairing request: the code both screens show, and allow or reject.
private struct PairingRequestView: View {
    let deviceName: String
    let code: String
    let isAndroid: Bool
    let onAllow: () -> Void
    let onReject: () -> Void
    @State private var isAllowing = false

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: isAndroid ? "apps.iphone" : "iphone")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.secondary)
            Text("“\(deviceName)”请求配对")
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.top, 12)
            Text(code)
                .font(.system(size: 38, weight: .medium, design: .rounded))
                .monospacedDigit()
                .kerning(8)
                // Kerning also trails the last digit; shift back to stay centered.
                .padding(.leading, 8)
                .accessibilityLabel(code.map(String.init).joined(separator: " "))
                .padding(.vertical, 14)
            Text("请确认手机上显示的也是这 4 位数字。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Button(action: onReject) { Text("拒绝").frame(maxWidth: .infinity) }
                    .keyboardShortcut(.cancelAction)
                // No Return shortcut: the window appears while the person may be typing elsewhere.
                Button {
                    isAllowing = true
                    onAllow()
                } label: { Text("允许").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .disabled(isAllowing)
            }
            .controlSize(.large)
            .padding(.top, 20)
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 22)
    }
}

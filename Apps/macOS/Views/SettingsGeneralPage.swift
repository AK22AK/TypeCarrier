import SwiftUI
import TypeCarrierCore

struct SettingsGeneralPage: View {
    @ObservedObject var store: MacCarrierStore

    var body: some View {
        Form {
            Section {
                Picker("外观", selection: Binding(
                    get: { store.appearance },
                    set: { store.setAppearance($0) }
                )) {
                    ForEach(AppAppearance.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .accessibilityIdentifier("appearance")
            }
            Section {
                Toggle("粘贴后恢复原剪贴板", isOn: Binding(
                    get: { store.restoresClipboardAfterAutomaticPaste },
                    set: { store.setRestoresClipboardAfterAutomaticPaste($0) }
                ))
            } footer: {
                SettingsFooter("收到的文字随时可以在历史里再复制。")
            }
            Section {
                Toggle("增强检测", isOn: Binding(
                    get: { store.usesEnhancedDetection },
                    set: { store.setUsesEnhancedDetection($0) }
                ))
            } header: { Text("输入状态感知（实验功能）") } footer: {
                SettingsFooter("手机打开「输入状态感知」后，这台 Mac 会告诉它光标是否在输入框。大多数应用不用开增强检测；开启后 Chrome、ChatGPT 等应用也能判断，但会让它们多占内存，关闭后要退出重开这些应用才恢复。")
            }
        }
        .formStyle(.grouped)
    }
}

/// The explanation under a settings group, aligned with its rows.
struct SettingsFooter: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

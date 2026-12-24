import SwiftUI
import TypeCarrierCore

/// Edits this device's name: the same fields and actions as the iOS and Android editors. The field
/// starts with the name in use. "使用系统名称" (only while a custom name is set) only fills the field;
/// like any edit, it takes effect on 保存, and 取消 keeps the old name.
struct MacDeviceNameEditor: View {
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

import SwiftUI

/// The settings part of the main window: three pages, switched in the toolbar.
struct SettingsPages: View {
    @ObservedObject var history: ReceivedHistoryModel
    let store: MacCarrierStore

    var body: some View {
        // Not a Group: its toolbar would belong to each page in turn, and the system would rebuild
        // the control on every switch, cutting off its sliding animation.
        VStack(spacing: 0) {
            switch history.page {
            case .diagnostics: SettingsDiagnosticsPage(store: store)
            case .about: SettingsAboutPage()
            default: SettingsGeneralPage(store: store)
            }
        }
        .toolbar {
            PageTitle("设置")
            ToolbarItem(placement: .principal) {
                Picker("设置", selection: Binding(get: { history.page }, set: { history.show($0) })) {
                    ForEach(MainPage.settings, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityIdentifier("settingsPages")
            }
        }
    }
}

import SwiftUI
import TypeCarrierCore

@main
struct TypeCarrieriOSApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// Applies the 外观 choice. The setting is read here and not in the App: there, only the first
/// change after a launch reached the window.
private struct RootView: View {
    @AppStorage(ComposerPreferenceKeys.appearance) private var appearance = AppAppearance.system

    var body: some View {
        ComposerView()
            .preferredColorScheme(appearance.colorScheme)
    }
}

private extension AppAppearance {
    /// nil follows the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

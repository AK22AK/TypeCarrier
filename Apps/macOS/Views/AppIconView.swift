import AppKit
import SwiftUI

/// An app's icon, or a neutral placeholder of the same size when the app is unknown or no longer
/// installed, so rows stay aligned.
struct AppIconView: View {
    let bundleIdentifier: String?
    let size: CGFloat

    var body: some View {
        Group {
            if let icon = AppIconCache.icon(for: bundleIdentifier) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: size * 0.24)
                    .fill(.quaternary)
                    .overlay {
                        Image(systemName: "text.alignleft")
                            .font(.system(size: size * 0.42))
                            .foregroundStyle(.secondary)
                    }
                    .padding(size * 0.07)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

@MainActor
enum AppIconCache {
    private static var icons: [String: NSImage] = [:]
    private static var menuIcons: [String: NSImage] = [:]
    private static var missing: Set<String> = []

    /// Menus draw an image at its own size, so menu items get a 16pt copy.
    static func menuIcon(for bundleIdentifier: String?) -> NSImage? {
        guard let bundleIdentifier, let icon = icon(for: bundleIdentifier) else { return nil }
        if let cached = menuIcons[bundleIdentifier] { return cached }
        guard let sized = icon.copy() as? NSImage else { return icon }
        sized.size = NSSize(width: 16, height: 16)
        menuIcons[bundleIdentifier] = sized
        return sized
    }

    static func icon(for bundleIdentifier: String?) -> NSImage? {
        guard let bundleIdentifier, !missing.contains(bundleIdentifier) else { return nil }
        if let icon = icons[bundleIdentifier] { return icon }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            missing.insert(bundleIdentifier)
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icons[bundleIdentifier] = icon
        return icon
    }
}

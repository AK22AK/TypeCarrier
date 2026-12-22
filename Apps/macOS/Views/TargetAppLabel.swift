import AppKit
import SwiftUI

/// The app a record was pasted into: its icon (when the app is still installed) and name.
struct TargetAppLabel: View {
    let name: String
    let bundleIdentifier: String?
    var iconSize: CGFloat = 14
    /// Show only the icon (the name goes in a tooltip); falls back to the name when there is no icon.
    var iconOnly = false

    var body: some View {
        let icon = AppIconCache.icon(for: bundleIdentifier)
        HStack(spacing: 3) {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: iconSize, height: iconSize)
                    .accessibilityHidden(true)
            }
            if !iconOnly || icon == nil {
                Text(name)
                    .lineLimit(1)
            }
        }
        .help("粘贴到 \(name)")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("粘贴到 \(name)")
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
        let sized = icon.copy() as! NSImage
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

import Foundation

/// Serializes the complete paste transaction, including its asynchronous clipboard restoration.
@MainActor
public final class CarrierPasteQueue {
    private var jobs: [@MainActor () async -> Void] = []
    private var isDraining = false

    public init() {}

    public func enqueue(_ job: @escaping @MainActor () async -> Void) {
        jobs.append(job)
        guard !isDraining else { return }
        isDraining = true
        Task { @MainActor in
            while !jobs.isEmpty {
                let next = jobs.removeFirst()
                await next()
            }
            isDraining = false
        }
    }
}

public enum ClipboardRestorePolicy {
    public static func shouldRestore(expectedChangeCount: Int, currentChangeCount: Int) -> Bool {
        expectedChangeCount == currentChangeCount
    }
}

/// Remote desktops and virtual machines copy this Mac's clipboard to the other computer a moment
/// after it changes, but forward the paste keys at once: pasting right away pastes the other
/// computer's previous clipboard. Measured with UU远程 on a good connection (2026-12-23, short
/// texts, four pastes each): 0.2 s failed once, 0.4 to 1 s never did. 1 s leaves room for a slower
/// connection.
public enum RemoteClipboardPolicy {
    public static let syncDelay: TimeInterval = 1

    static let bundleIdentifiers: Set<String> = [
        "com.apple.ScreenSharing",
        "com.microsoft.rdc.macos",
        "com.netease.uuremote",
        "com.teamviewer.TeamViewer",
        "com.philandro.anydesk",
        "com.realvnc.vncviewer",
        "com.parallels.desktop.console",
        "com.vmware.fusion",
        "com.utmapp.UTM",
    ]

    /// How long to wait between writing the clipboard and pasting into this app; nil for local apps.
    public static func delayBeforePaste(frontBundleIdentifier: String?) -> TimeInterval? {
        guard let frontBundleIdentifier, bundleIdentifiers.contains(frontBundleIdentifier) else { return nil }
        return syncDelay
    }
}

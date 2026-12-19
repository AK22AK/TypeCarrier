import AppKit
import TypeCarrierCore

/// Follows the app a paste would land in: the front app, or the lock screen. It reads only what
/// macOS hands out for free (no accessibility tree, no switches in other apps), so it can run the
/// whole time the receiver does. Whether the focus is a text input is not judged here.
@MainActor
final class FrontAppWatcher {
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var isLocked = false
    private var onChange: ((DeliveryTarget) -> Void)?

    func start(onChange: @escaping (DeliveryTarget) -> Void) {
        guard observers.isEmpty else { return }
        self.onChange = onChange
        isLocked = Self.isScreenLocked()

        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        observers = [
            (workspace, workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.report() }
            }),
            (distributed, distributed.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isLocked = true
                    self?.report()
                }
            }),
            (distributed, distributed.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.isLocked = false
                    self?.report()
                }
            }),
        ]
        report()
    }

    func stop() {
        observers.forEach { center, token in center.removeObserver(token) }
        observers = []
        onChange = nil
    }

    private func report() {
        let app = NSWorkspace.shared.frontmostApplication
        onChange?(DeliveryTarget(
            state: isLocked ? .locked : .unknown,
            appName: app?.localizedName,
            bundleIdentifier: app?.bundleIdentifier
        ))
    }

    private static func isScreenLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool ?? false
    }
}

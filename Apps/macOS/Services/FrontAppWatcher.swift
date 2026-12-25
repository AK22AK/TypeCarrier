import AppKit
import ApplicationServices
import Carbon
import TypeCarrierCore

/// Follows where a paste would land: the front app, or the lock screen. That much macOS hands out
/// for free, so it runs the whole time the receiver does.
///
/// Whether the focus is a text input is read only while `sensesFocus` is on (a phone with input
/// sensing on has the composer in front), again whenever the front app's focused element changes,
/// not on a timer (only the system's secure-input flag is). How far that goes is this Mac's choice: see
/// `DeliveryTargetInspector.usesEnhancedDetection`.
@MainActor
final class FrontAppWatcher {
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var isLocked = false
    private var onChange: ((DeliveryTarget) -> Void)?
    private var focusObserver: AXObserver?
    private var observedPID: pid_t?
    private var pendingReport: Task<Void, Never>?
    private var secureInputTimer: Timer?
    private var secureInputWasOn = false

    var sensesFocus = false {
        didSet {
            guard sensesFocus != oldValue else { return }
            if sensesFocus {
                observeFocusOfFrontApp()
                watchSecureInput()
            } else {
                stopObservingFocus()
                secureInputTimer?.invalidate()
                secureInputTimer = nil
                DeliveryTargetInspector.shared.releaseTrees()
            }
            report()
        }
    }

    func start(onChange: @escaping (DeliveryTarget) -> Void) {
        guard observers.isEmpty else { return }
        self.onChange = onChange
        isLocked = Self.isScreenLocked()

        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        observers = [
            (workspace, workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if self.sensesFocus { self.observeFocusOfFrontApp() }
                    self.report()
                }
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
        if sensesFocus {
            sensesFocus = false
        }
    }

    /// Reads again after a setting changed what can be read.
    func refresh() {
        guard onChange != nil else { return }
        report()
    }

    private func report() {
        pendingReport?.cancel()
        pendingReport = nil
        let app = NSWorkspace.shared.frontmostApplication
        guard sensesFocus, !isLocked else {
            onChange?(DeliveryTarget(
                state: isLocked ? .locked : .unknown,
                appName: app?.localizedName,
                bundleIdentifier: app?.bundleIdentifier
            ))
            return
        }
        let reading = DeliveryTargetInspector.shared.read()
        onChange?(reading.target)
        if reading.isWarmingUp {
            // A Chromium app was just asked for its tree, which takes two to four seconds to build
            // and sends no focus notification when done: read again each second until it answers.
            pendingReport = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.report()
            }
        }
    }

    /// Focus notifications come in bursts (a window and its field at once): read after they settle.
    fileprivate func focusDidChange() {
        pendingReport?.cancel()
        pendingReport = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            self?.report()
        }
    }

    /// Moving in or out of a password field on a web page sends no focus notification while the
    /// browser's tree is off, and macOS has none for secure input. Asking for the flag involves no
    /// other app; the focus itself is read only when it changed.
    private func watchSecureInput() {
        secureInputWasOn = IsSecureEventInputEnabled()
        secureInputTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let isOn = IsSecureEventInputEnabled()
                guard isOn != self.secureInputWasOn else { return }
                self.secureInputWasOn = isOn
                self.report()
            }
        }
        secureInputTimer?.tolerance = 0.3
    }

    private func observeFocusOfFrontApp() {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            stopObservingFocus()
            return
        }
        guard pid != observedPID else { return }
        stopObservingFocus()
        var observer: AXObserver?
        guard AXObserverCreate(pid, frontAppFocusCallback, &observer) == .success, let observer else { return }
        let appElement = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        for notification in [kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification] {
            AXObserverAddNotification(observer, appElement, notification as CFString, refcon)
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        focusObserver = observer
        observedPID = pid
    }

    private func stopObservingFocus() {
        pendingReport?.cancel()
        pendingReport = nil
        if let focusObserver {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(focusObserver), .defaultMode)
        }
        focusObserver = nil
        observedPID = nil
    }

    private static func isScreenLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool ?? false
    }
}

private func frontAppFocusCallback(_ observer: AXObserver, _ element: AXUIElement, _ notification: CFString, _ refcon: UnsafeMutableRawPointer?) {
    guard let refcon else { return }
    let watcher = Unmanaged<FrontAppWatcher>.fromOpaque(refcon).takeUnretainedValue()
    MainActor.assumeIsolated { watcher.focusDidChange() }
}

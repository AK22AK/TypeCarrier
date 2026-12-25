import AppKit
import Combine
import OSLog
import TypeCarrierCore

@MainActor
final class MacAppCoordinator: NSObject, ObservableObject {
    /// Not "main": that name restores the column widths saved by the old three-column window.
    static let mainWindowID = "history"
    static let pairingWindowID = "pairing"
    private(set) lazy var store = MacCarrierStore()
    private(set) lazy var history: ReceivedHistoryModel = {
        let history = ReceivedHistoryModel(store: store, editor: recordEditor)
        history.resolveEdits = { [weak self] onCancel, action in
            self?.resolveRecordEdits(onCancel: onCancel, then: action)
        }
        return history
    }()
    let recordEditor = ReceivedRecordEditor()
    private var isPresentingEditPrompt = false
    private var closeGuard: ManagementWindowCloseGuard?

    private let logger = Logger(subsystem: "org.typecarrier.mac", category: "Lifecycle")
    private let hotKeyMonitor = GlobalHotKeyMonitor()
    private var windowActions: WindowActions?
    private var pendingWindowRequests: [(WindowActions) -> Void] = []
    /// The main window while it is open. The app has a Dock icon only while there is one.
    private var openWindows: Set<ObjectIdentifier> = []
    private var windowCloseObserver: NSObjectProtocol?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var pairingRequestCancellable: AnyCancellable?
    private var sleepStartedAt: Date?
    private var lastWakeRestartAt: Date?
    private let wakeRestartDebounceInterval: TimeInterval = 2

    /// Before any window exists, so none shows the other colors first.
    func applicationWillFinishLaunching(_ notification: Notification) {
        store.applyAppearance()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        updateActivationPolicy()
        observeWindowClose()
        _ = store // Start receiving even when the management window has never opened.
        hotKeyMonitor.register { [weak self] in
            self?.showMainWindow()
        }
        observeWorkspaceWake()
        observePairingRequests()
        #if DEBUG
        DebugScreenCapture.install(coordinator: self)
        DeliveryTargetPanelController.installIfRequested()
        DebugAccessibilitySwitch.install()
        #endif
    }

    /// A phone's pairing request gets its own small window, so answering it never brings the
    /// main window forward.
    private func observePairingRequests() {
        pairingRequestCancellable = store.$v2Receiver
            .map { $0.$pendingPairing }
            .switchToLatest()
            .map { $0?.id }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] id in
                self?.perform { actions in
                    if id == nil {
                        actions.dismissPairing()
                    } else {
                        actions.openPairing()
                        NSApp.activate(ignoringOtherApps: true)
                    }
                }
            }
    }

    /// SwiftUI only opens scenes from a view, so the menu bar label hands its actions over here.
    struct WindowActions {
        let openMain: () -> Void
        let openPairing: () -> Void
        let dismissPairing: () -> Void
    }

    func installWindowActions(_ actions: WindowActions) {
        windowActions = actions
        let requests = pendingWindowRequests
        pendingWindowRequests = []
        requests.forEach { $0(actions) }
    }

    /// A reopen event may arrive before the menu bar label has installed the actions.
    private func perform(_ request: @escaping (WindowActions) -> Void) {
        if let windowActions { request(windowActions) } else { pendingWindowRequests.append(request) }
    }

    func showMainWindow() {
        if let window = mainWindow, window.isMiniaturized { window.deminiaturize(nil) }
        perform { actions in
            actions.openMain()
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// The window comes first: a question about unsaved edits is a sheet on it.
    func show(_ page: MainPage) {
        showMainWindow()
        history.show(page)
    }

    /// The main window reports itself here when it appears.
    func windowDidAppear(_ window: NSWindow) {
        openWindows.insert(ObjectIdentifier(window))
        updateActivationPolicy()
        updateEditingCloseGuard()
    }

    #if DEBUG
    func showSamplePairing() {
        DebugPairingSample.shared.isShown = true
        perform { $0.openPairing() }
    }
    #endif

    private var mainWindow: NSWindow? {
        NSApp.windows.first { $0.identifier?.rawValue == Self.mainWindowID }
    }

    /// Puts the newest received text on the clipboard; the menu never shows the text itself.
    func copyLatestRecord() {
        guard let record = store.receivedHistory.max(by: { $0.createdAt < $1.createdAt }) else { return }
        copy(record)
    }

    func copy(_ record: CarrierRecord) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(record.text, forType: .string)
    }

    @discardableResult
    func saveRecordEdits() -> Bool {
        finishRecordTextComposition()
        var failure = "这条接收记录已不存在，未保存的文字仍保留在编辑框中。"
        let succeeded = recordEditor.save(persist: { id, text in
            guard let record = self.store.receivedHistory.first(where: { $0.id == id }) else { return false }
            let succeeded = self.store.updateText(for: record, text: text)
            if !succeeded { failure = self.store.lastPasteResult.status }
            return succeeded
        }, failureMessage: { failure })
        if succeeded { updateEditingCloseGuard() }
        return succeeded
    }

    /// Called before a selection, filter, close, or quit is allowed to change.
    func resolveRecordEdits(onCancel: @escaping () -> Void = {}, then action: @escaping () -> Void) {
        finishRecordTextComposition()
        guard recordEditor.hasChanges else {
            recordEditor.discard()
            updateEditingCloseGuard()
            action()
            return
        }
        guard !isPresentingEditPrompt,
              let window = mainWindow,
              window.attachedSheet == nil else {
            onCancel()
            return
        }
        isPresentingEditPrompt = true
        let alert = NSAlert()
        alert.messageText = "保存对接收记录的修改？"
        alert.informativeText = "不保存会丢弃本次编辑。取消将继续编辑当前记录。"
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "不保存")
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.isPresentingEditPrompt = false
                switch response {
                case .alertFirstButtonReturn:
                    if self.saveRecordEdits() { action() } else { onCancel() }
                case .alertSecondButtonReturn:
                    self.recordEditor.discard()
                    self.updateEditingCloseGuard()
                    action()
                default:
                    onCancel()
                }
            }
        }
    }

    func deleteConfirmedRecords(_ records: [CarrierRecord]) {
        for record in records {
            if store.delete(record), recordEditor.recordID == record.id {
                recordEditor.discard()
            }
        }
    }

    /// A composing input method may not publish its text binding until commit.
    func finishRecordTextComposition() {
        guard recordEditor.recordID != nil,
              let window = mainWindow,
              let input = window.firstResponder as? NSTextView, input.hasMarkedText() else { return }
        input.unmarkText()
        recordEditor.draft = input.string
    }

    func updateEditingCloseGuard() {
        guard let window = mainWindow else { return }
        guard recordEditor.recordID != nil else {
            closeGuard?.restoreDelegate(on: window)
            closeGuard = nil
            return
        }
        if let closeGuard, window.delegate === closeGuard { return }
        let guardDelegate = ManagementWindowCloseGuard(coordinator: self, forwardingTo: window.delegate)
        closeGuard = guardDelegate
        window.delegate = guardDelegate
    }

    private func updateActivationPolicy() {
        let policy: NSApplication.ActivationPolicy = openWindows.isEmpty ? .accessory : .regular
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
    }

    /// Only a real close removes the Dock icon; minimizing, menus and panels do not.
    private func observeWindowClose() {
        windowCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let window = notification.object as? NSWindow else { return }
            MainActor.assumeIsolated {
                guard let self, self.openWindows.remove(ObjectIdentifier(window)) != nil else { return }
                self.updateActivationPolicy()
                // Opened again, the window starts at the history.
                self.history.show(.records)
            }
        }
    }

    private func observeWorkspaceWake() {
        let notificationCenter = NSWorkspace.shared.notificationCenter
        let sleepNotifications: [NSNotification.Name] = [
            NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification,
        ]
        let wakeNotifications: [NSNotification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
        ]

        let sleepObservers = sleepNotifications.map { name in
            notificationCenter.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let notificationName = notification.name.rawValue
                Task { @MainActor [weak self] in
                    self?.handleSleep(notificationName: notificationName)
                }
            }
        }

        let wakeObservers = wakeNotifications.map { name in
            notificationCenter.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let notificationName = notification.name.rawValue
                Task { @MainActor [weak self] in
                    self?.handleWake(notificationName: notificationName)
                }
            }
        }

        workspaceObservers = sleepObservers + wakeObservers
    }

    private func handleSleep(notificationName: String) {
        sleepStartedAt = Date()
        logger.info("Workspace sleep notification: \(notificationName, privacy: .public)")
        store.recordLifecycleMarker(
            "mac.sleep",
            message: "Workspace sleep notification received: \(notificationName)."
        )
    }

    private func handleWake(notificationName: String) {
        let now = Date()
        let sleepDuration = sleepStartedAt.map { now.timeIntervalSince($0) }

        logger.info("Workspace wake notification: \(notificationName, privacy: .public)")
        store.recordLifecycleMarker(
            "mac.wake",
            message: "Workspace wake notification received: \(notificationName)."
        )

        if let lastWakeRestartAt,
           now.timeIntervalSince(lastWakeRestartAt) < wakeRestartDebounceInterval {
            store.recordLifecycleMarker(
                "receiver.restart.wakeSkipped",
                message: "Skipped duplicate wake restart for \(notificationName)."
            )
            return
        }

        lastWakeRestartAt = now
        store.restartAfterWake(notificationName: notificationName, sleepDuration: sleepDuration)
    }
}

extension MacAppCoordinator: NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        finishRecordTextComposition()
        guard recordEditor.hasChanges else { return .terminateNow }
        guard !isPresentingEditPrompt,
              let window = mainWindow,
              window.attachedSheet == nil else { return .terminateCancel }
        resolveRecordEdits(onCancel: { sender.reply(toApplicationShouldTerminate: false) }) {
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return false
    }
}

/// Forward every existing SwiftUI window-delegate callback except the close veto.
@MainActor
private final class ManagementWindowCloseGuard: NSObject, NSWindowDelegate {
    private weak var coordinator: MacAppCoordinator?
    private weak var originalDelegate: (any NSWindowDelegate)?

    init(coordinator: MacAppCoordinator, forwardingTo delegate: (any NSWindowDelegate)?) {
        self.coordinator = coordinator
        originalDelegate = delegate
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let coordinator else { return originalDelegate?.windowShouldClose?(sender) ?? true }
        coordinator.finishRecordTextComposition()
        if coordinator.recordEditor.hasChanges {
            coordinator.resolveRecordEdits { [weak sender] in
                // Let AppKit finish removing the confirmation sheet before retrying close.
                DispatchQueue.main.async { sender?.performClose(nil) }
            }
            return false
        }
        coordinator.recordEditor.discard()
        restoreDelegate(on: sender)
        return originalDelegate?.windowShouldClose?(sender) ?? true
    }

    func restoreDelegate(on window: NSWindow) {
        if window.delegate === self { window.delegate = originalDelegate }
    }

    override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || MainActor.assumeIsolated { originalDelegate?.responds(to: selector) ?? false }
    }

    override func forwardingTarget(for selector: Selector!) -> Any? {
        let target = MainActor.assumeIsolated { () -> WindowDelegateTarget? in
            guard let originalDelegate, originalDelegate.responds(to: selector) else { return nil }
            return WindowDelegateTarget(delegate: originalDelegate)
        }
        return target?.delegate ?? super.forwardingTarget(for: selector)
    }
}

// AppKit delegate forwarding is synchronous on the main thread. This box carries
// the non-Sendable Objective-C reference out of the checked assumeIsolated call.
private struct WindowDelegateTarget: @unchecked Sendable {
    let delegate: any NSWindowDelegate
}

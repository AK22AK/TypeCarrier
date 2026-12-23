import AppKit
import ApplicationServices
import Carbon
import TypeCarrierCore

/// Reads where a paste would land right now: the front app and whether its focus is a text input.
/// Most apps report their focus on their own. Chromium and Electron apps build their accessibility
/// tree only when asked. Every one of them is asked for the light switch (AXManualAccessibility:
/// little cost measured, and it can be turned off again), which most Electron apps accept. Browsers
/// and a few Electron apps (ChatGPT) refuse it and need AXEnhancedUserInterface, which
/// costs them memory until they quit, so they are asked only with `usesEnhancedDetection`, a setting
/// on this Mac that is off by default. A tree is requested once per process and stays on until
/// `releaseTrees()`; the first reading after that takes about two seconds.
@MainActor
final class DeliveryTargetInspector {
    /// One instance, so each app's accessibility tree is requested once however many places read.
    static let shared = DeliveryTargetInspector()

    private init() {
        // Other apps keep their tree after this one quits, so turn the switches back off first.
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { DeliveryTargetInspector.shared.releaseTrees() }
        }
    }

    struct Reading: Equatable {
        var target: DeliveryTarget
        var facts: DeliveryTargetFacts
        /// The tree was requested less than `warmUpInterval` ago, so `unknown` may still change.
        var isWarmingUp: Bool
    }

    /// Whether apps that refuse the light switch may be asked with the heavy one. A change starts over, so each app is asked by the new rule.
    var usesEnhancedDetection = false {
        didSet {
            if usesEnhancedDetection != oldValue { releaseTrees() }
        }
    }

    /// Electron answers in about two seconds, Chrome in three and a half (measured 2026-12-18).
    static let warmUpInterval: TimeInterval = 6
    private var treeRequestedAt: [pid_t: Date] = [:]
    /// The switch each app accepted, so `releaseTrees()` turns off only what was turned on here.
    private var switchTurnedOn: [pid_t: String] = [:]
    /// How many times each app was asked; see `maximumTreeRequests`.
    private var treeRequestCount: [pid_t: Int] = [:]
    /// An app asked too early (still starting up) can ignore the switch, so one that still shows no
    /// focus after the warm-up is asked once more; past that it is taken as unreadable.
    static let maximumTreeRequests = 2

    func read() -> Reading {
        let app = NSWorkspace.shared.frontmostApplication
        // A Chromium app reports no focus at all until its tree is on. Whoever turned it on (this
        // inspector, the app itself, another assistive tool), a focus it does report is reliable.
        var facts = DeliveryTargetFacts(
            engine: app.map(Self.engine(of:)) ?? .native,
            screenLocked: Self.isScreenLocked(),
            secureInput: IsSecureEventInputEnabled()
        )
        var isWarmingUp = false

        if let app {
            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(appElement, 0.25)
            if facts.engine == .chromium {
                isWarmingUp = requestTree(app: app, element: appElement)
            }
            if let element = Self.focusedElement(of: appElement) {
                Self.describe(element, into: &facts)
            } else if facts.engine == .chromium, !isWarmingUp, retryTree(app: app) {
                isWarmingUp = requestTree(app: app, element: appElement)
            }
        }

        let target = DeliveryTarget(
            state: DeliveryTargetClassifier.state(for: facts),
            appName: app?.localizedName,
            bundleIdentifier: app?.bundleIdentifier
        )
        return Reading(target: target, facts: facts, isWarmingUp: isWarmingUp && target.state == .unknown)
    }

    /// Returns whether the tree was requested recently enough that it may still be building.
    private func requestTree(app: NSRunningApplication, element: AXUIElement) -> Bool {
        let pid = app.processIdentifier
        // A switch set while the app is still launching can be lost; wait until it has finished.
        guard app.isFinishedLaunching else { return true }
        if let requestedAt = treeRequestedAt[pid] {
            return switchTurnedOn[pid] != nil && Date().timeIntervalSince(requestedAt) < Self.warmUpInterval
        }
        treeRequestedAt = treeRequestedAt.filter { NSRunningApplication(processIdentifier: $0.key) != nil }
        treeRequestedAt[pid] = Date()
        treeRequestCount[pid, default: 0] += 1
        // Electron answers AXManualAccessibility. Chrome refuses it and builds its web-content tree
        // only after AXEnhancedUserInterface, the switch VoiceOver uses.
        // Chrome reports an error for the latter and still turns it on.
        let manual = AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        if manual == .success {
            switchTurnedOn[pid] = "AXManualAccessibility"
        } else if usesEnhancedDetection {
            AXUIElementSetAttributeValue(element, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            switchTurnedOn[pid] = "AXEnhancedUserInterface"
        }
        return switchTurnedOn[pid] != nil
    }

    /// Forgets an earlier request whose warm-up passed with no focus to read, so the next
    /// `requestTree` asks again; false once the app has been asked `maximumTreeRequests` times.
    private func retryTree(app: NSRunningApplication) -> Bool {
        let pid = app.processIdentifier
        guard treeRequestedAt[pid] != nil, treeRequestCount[pid, default: 0] < Self.maximumTreeRequests else { return false }
        treeRequestedAt[pid] = nil
        return true
    }

    /// Turns the switches back off once nobody needs the focus. Electron then drops its tree; Chrome
    /// keeps the memory it took until it quits, but stops the window animations the switch brings.
    func releaseTrees() {
        for (pid, attribute) in switchTurnedOn where NSRunningApplication(processIdentifier: pid) != nil {
            let element = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(element, 0.25)
            AXUIElementSetAttributeValue(element, attribute as CFString, kCFBooleanFalse)
        }
        switchTurnedOn = [:]
        treeRequestedAt = [:]
        treeRequestCount = [:]
    }

    private static func focusedElement(of appElement: AXUIElement) -> AXUIElement? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        let element = unsafeDowncast(value, to: AXUIElement.self)
        AXUIElementSetMessagingTimeout(element, 0.25)
        return element
    }

    private static func describe(_ element: AXUIElement, into facts: inout DeliveryTargetFacts) {
        facts.role = string(element, kAXRoleAttribute)
        facts.subrole = string(element, kAXSubroleAttribute)
        var settable = DarwinBoolean(false)
        facts.valueSettable = AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable) == .success
            && settable.boolValue
        facts.hasSelectedTextRange = has(element, kAXSelectedTextRangeAttribute)
        facts.hasEditableAncestor = has(element, "AXEditableAncestor")
        facts.isInWebContent = isInWebContent(element, role: facts.role)
    }

    /// Looks for a web page around the focus, only for the roles where it changes the answer.
    private static func isInWebContent(_ element: AXUIElement, role: String?) -> Bool {
        if role == "AXWebArea" { return true }
        guard let role, DeliveryTargetClassifier.opaqueRoles.contains(role) else { return false }
        var current = element
        for _ in 0..<40 {
            var value: AnyObject?
            guard AXUIElementCopyAttributeValue(current, kAXParentAttribute as CFString, &value) == .success,
                  let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return false }
            current = unsafeDowncast(value, to: AXUIElement.self)
            AXUIElementSetMessagingTimeout(current, 0.25)
            let parentRole = string(current, kAXRoleAttribute)
            if parentRole == "AXWebArea" { return true }
            if parentRole == nil || parentRole == kAXWindowRole { return false }
        }
        return false
    }

    private static func engine(of app: NSRunningApplication) -> DeliveryTargetFacts.Engine {
        guard let bundleURL = app.bundleURL else { return .native }
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: bundleURL.appending(path: "Contents/Resources/app.asar").path) {
            return .chromium
        }
        let frameworks = (try? fileManager.contentsOfDirectory(atPath: bundleURL.appending(path: "Contents/Frameworks").path)) ?? []
        let chromiumMarkers = ["Electron Framework", "Chromium", "Google Chrome Framework", "Microsoft Edge Framework", "Brave Browser Framework"]
        return frameworks.contains { name in chromiumMarkers.contains { name.contains($0) } } ? .chromium : .native
    }

    private static func isScreenLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    private static func has(_ element: AXUIElement, _ attribute: String) -> Bool {
        var value: AnyObject?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success && value != nil
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
}

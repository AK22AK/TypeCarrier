import AppKit
import ApplicationServices
import Carbon
import TypeCarrierCore

/// Reads where a paste would land right now: the front app and whether its focus is a text input.
/// Chromium and Electron apps build their accessibility tree only when asked, so the inspector
/// turns it on once per process (AXManualAccessibility) and leaves it on; the first reading after
/// that takes about two seconds.
@MainActor
final class DeliveryTargetInspector {
    /// One instance, so each app's accessibility tree is requested once however many places read.
    static let shared = DeliveryTargetInspector()

    struct Reading: Equatable {
        var target: DeliveryTarget
        var facts: DeliveryTargetFacts
        /// The tree was requested less than `warmUpInterval` ago, so `unknown` may still change.
        var isWarmingUp: Bool
    }

    static let warmUpInterval: TimeInterval = 3
    private var treeRequestedAt: [pid_t: Date] = [:]

    func read() -> Reading {
        let app = NSWorkspace.shared.frontmostApplication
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
        if let requestedAt = treeRequestedAt[pid] {
            return Date().timeIntervalSince(requestedAt) < Self.warmUpInterval
        }
        treeRequestedAt = treeRequestedAt.filter { NSRunningApplication(processIdentifier: $0.key) != nil }
        treeRequestedAt[pid] = Date()
        // Electron answers AXManualAccessibility. Chrome refuses it and builds its web-content tree
        // only after AXEnhancedUserInterface, the switch VoiceOver uses.
        let manual = AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        if manual != .success {
            AXUIElementSetAttributeValue(element, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        }
        return true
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

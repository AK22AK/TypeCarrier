#if DEBUG
import AppKit
import ApplicationServices

/// Debug builds only: lets a script turn the Chromium accessibility switches on and off for one
/// process, to measure what they cost and whether turning them off gives the memory back.
///
/// Post the distributed notification `org.typecarrier.debug.axswitch` with the object
/// - `"set:<pid>:<attribute>:<1|0>:<path>"`: sets AXManualAccessibility or AXEnhancedUserInterface
///   and writes the AXError code as JSON;
/// - `"probe:<pid>:<path>"`: polls the process's focused element every 50 ms for up to 10 s and
///   writes how long until it reads as a text input (-1 if it never does);
/// - `"panel:off"`: hides the target panel, so its own warm-up does not interfere.
@MainActor
enum DebugAccessibilitySwitch {
    static let notification = Notification.Name("org.typecarrier.debug.axswitch")
    private static var observer: NSObjectProtocol?

    static func install() {
        observer = DistributedNotificationCenter.default().addObserver(forName: notification, object: nil, queue: .main) { note in
            let parts = (note.object as? String ?? "").split(separator: ":").map(String.init)
            MainActor.assumeIsolated { handle(parts) }
        }
    }

    private static func handle(_ parts: [String]) {
        switch parts.first {
        case "set" where parts.count == 5:
            guard let pid = pid_t(parts[1]) else { return }
            let element = AXUIElementCreateApplication(pid)
            let value: CFBoolean = parts[3] == "1" ? kCFBooleanTrue : kCFBooleanFalse
            let result = AXUIElementSetAttributeValue(element, parts[2] as CFString, value)
            write(["result": Int(result.rawValue)], to: parts[4])
        case "probe" where parts.count == 3:
            guard let pid = pid_t(parts[1]) else { return }
            probe(pid: pid, startedAt: Date(), path: parts[2])
        case "panel" where parts.count == 2:
            DeliveryTargetPanelController.shared.setShown(parts[1] == "on")
        default:
            break
        }
    }

    private static func probe(pid: pid_t, startedAt: Date, path: String) {
        let elapsed = Date().timeIntervalSince(startedAt)
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.25)
        var focused: AnyObject?
        var role = ""
        if AXUIElementCopyAttributeValue(element, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
           let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() {
            var value: AnyObject?
            if AXUIElementCopyAttributeValue(unsafeDowncast(focused, to: AXUIElement.self), kAXRoleAttribute as CFString, &value) == .success {
                role = value as? String ?? ""
            }
        }
        if ["AXTextArea", "AXTextField"].contains(role) {
            write(["ms": Int(elapsed * 1000), "role": role], to: path)
        } else if elapsed > 10 {
            write(["ms": -1, "role": role], to: path)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                MainActor.assumeIsolated { probe(pid: pid, startedAt: startedAt, path: path) }
            }
        }
    }

    private static func write(_ object: [String: Any], to path: String) {
        let data = try? JSONSerialization.data(withJSONObject: object)
        try? data?.write(to: URL(fileURLWithPath: path))
    }
}
#endif

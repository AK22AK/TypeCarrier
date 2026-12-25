import AppKit
import ApplicationServices
import TypeCarrierCore

struct PasteInjectionResult: Equatable {
    static let idle = PasteInjectionResult(status: "尚未测试", succeeded: false)

    let status: String
    let diagnosticDetail: String
    let succeeded: Bool
    let pasteStatus: CarrierDeliveryReceipt.PasteStatus
    let date: Date

    init(
        status: String,
        diagnosticDetail: String? = nil,
        succeeded: Bool,
        pasteStatus: CarrierDeliveryReceipt.PasteStatus? = nil,
        date: Date = Date()
    ) {
        self.status = status
        self.diagnosticDetail = diagnosticDetail ?? status
        self.succeeded = succeeded
        self.pasteStatus = pasteStatus ?? (succeeded ? .posted : .failed)
        self.date = date
    }

    var fullDetail: String {
        guard diagnosticDetail != status else {
            return status
        }

        return "\(status) | \(diagnosticDetail)"
    }

}

@MainActor
struct PasteInjector {
    private let accessibilityChecker = AccessibilityPermissionChecker()

    func paste(
        text: String,
        restoreDelay: TimeInterval? = nil,
        postPasteAction: CarrierPostPasteAction? = nil
    ) async -> PasteInjectionResult {
        var trace = PasteInjectionTrace(text: text)
        guard accessibilityChecker.isTrusted(prompt: false) else {
            trace.add("accessibilityTrusted", "false")
            return PasteInjectionResult(
                status: "已接收文本，但需要辅助功能权限才能自动粘贴",
                diagnosticDetail: trace.summary,
                succeeded: false
            )
        }
        trace.add("accessibilityTrusted", "true")

        trace.mark("start")
        let focusedTextTarget = FocusedTextTarget.current(trace: &trace)
        trace.mark("focusRead")
        let pasteboard = NSPasteboard.general
        let previousItems = pasteboard.pasteboardItems?.map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        } ?? []

        let pastedItem = NSPasteboardItem()
        pastedItem.setString(text, forType: .string)
        guard Self.writeLocalOnly([pastedItem], to: pasteboard) else {
            trace.add("pasteboardWrite", "failed")
            if restoreDelay != nil {
                await restoreClipboard(previousItems: previousItems, changeCount: pasteboard.changeCount, delay: 0)
            }
            return PasteInjectionResult(
                status: "写入剪贴板失败",
                diagnosticDetail: trace.summary,
                succeeded: false
            )
        }
        let pasteboardChangeCount = pasteboard.changeCount
        trace.mark("pasteboardWritten")
        trace.add("pasteboardWrite", "success")
        trace.add("pasteboardChangeCount", "\(pasteboardChangeCount)")

        if let delay = RemoteClipboardPolicy.delayBeforePaste(
            frontBundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        ) {
            try? await Task.sleep(for: .seconds(delay))
            trace.mark("remoteClipboardSynced")
        }

        // Restore even on a failed event injection, while the queue still owns the transaction.
        guard postCommandV() else {
            trace.add("commandVPosted", "false")
            if let restoreDelay {
                await restoreClipboard(previousItems: previousItems, changeCount: pasteboardChangeCount, delay: restoreDelay)
            }
            return PasteInjectionResult(
                status: "发送 Command-V 失败",
                diagnosticDetail: trace.summary,
                succeeded: false
            )
        }
        trace.add("commandVPosted", "true")
        trace.mark("commandVPosted")
        await waitForPasteDelivery()
        trace.add("postWaitSeconds", "0.25")
        focusedTextTarget?.recordPostPasteState(expectedText: text, trace: &trace)
        trace.mark("verified")
        let status: String
        let succeeded: Bool
        let pasteStatus: CarrierDeliveryReceipt.PasteStatus
        switch postPasteAction {
        case .pressReturn:
            trace.add("postPasteAction", "pressReturn")
            if postReturn() {
                trace.add("returnPosted", "true")
                status = "已接收文本，已发送粘贴和回车指令"
                succeeded = true
                pasteStatus = .posted
            } else {
                trace.add("returnPosted", "false")
                status = "已接收文本，已发送粘贴指令，但发送回车失败"
                succeeded = false
                pasteStatus = .unverifiedPosted
            }
        case nil:
            status = "已接收文本，已发送粘贴指令"
            succeeded = true
            pasteStatus = .posted
        }

        if let restoreDelay {
            trace.add("clipboardRestoreDelaySeconds", String(format: "%.2f", restoreDelay))
            trace.add("clipboardRestore", "awaitedAfterCommandV")
            await restoreClipboard(
                previousItems: previousItems,
                changeCount: pasteboardChangeCount,
                delay: restoreDelay
            )
        } else {
            trace.add("clipboardRestore", "disabledBySetting")
        }
        return PasteInjectionResult(
            status: status,
            diagnosticDetail: trace.summary,
            succeeded: succeeded,
            pasteStatus: pasteStatus
        )
    }

    private func restoreClipboard(previousItems: [[(NSPasteboard.PasteboardType, Data)]], changeCount: Int, delay: TimeInterval) async {
        try? await Task.sleep(for: .seconds(delay))
        let board = NSPasteboard.general
        guard ClipboardRestorePolicy.shouldRestore(expectedChangeCount: changeCount, currentChangeCount: board.changeCount) else {
            return
        }
        let restoredItems = previousItems.map { data in
            let item = NSPasteboardItem()
            for (type, value) in data { item.setData(value, forType: type) }
            return item
        }
        // The restored content already synced when the user first copied it; keep it from syncing again.
        Self.writeLocalOnly(restoredItems, to: board)
    }

    /// Text the phone just sent must not travel back to it: `.currentHostOnly` keeps the write off
    /// Universal Clipboard, and the nspasteboard.org markers ask clipboard history tools not to record
    /// it. Third-party cross-device sync (for example an input method's) polls the pasteboard and
    /// ignores these markers, so it can still pick the text up. Applies to this write only; the next
    /// copy from any app clears these flags.
    @discardableResult
    private static func writeLocalOnly(_ items: [NSPasteboardItem], to pasteboard: NSPasteboard) -> Bool {
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        guard !items.isEmpty else {
            return true
        }
        for item in items {
            for marker in skipSyncMarkerTypes {
                item.setData(Data(), forType: marker)
            }
        }
        return pasteboard.writeObjects(items)
    }

    private static let skipSyncMarkerTypes: [NSPasteboard.PasteboardType] = [
        NSPasteboard.PasteboardType("org.nspasteboard.TransientType"),
        NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType"),
        NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
        // Older transient marker some clipboard tools still check instead of the nspasteboard.org ones.
        NSPasteboard.PasteboardType("de.petermaurer.TransientPasteboardType"),
    ]

    private func postCommandV() -> Bool {
        let keyCodeForV: CGKeyCode = 9
        return postKeyPress(keyCode: keyCodeForV, flags: .maskCommand)
    }

    private func postReturn() -> Bool {
        let keyCodeForReturn: CGKeyCode = 36
        return postKeyPress(keyCode: keyCodeForReturn)
    }

    private func postKeyPress(keyCode: CGKeyCode, flags: CGEventFlags = []) -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)
        guard
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        else {
            return false
        }

        keyDown.flags = flags
        keyUp.flags = flags
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
        return true
    }

    private func waitForPasteDelivery() async {
        try? await Task.sleep(for: .milliseconds(250))
    }

}

private struct PasteInjectionTrace {
    private var fields: [(String, String)] = []
    private let startedAt = ContinuousClock.now

    init(text: String) {
        add("textChars", "\(text.count)")
        add("textUTF16", "\(text.utf16.count)")
    }

    mutating func add(_ key: String, _ value: String) {
        fields.append((key, value))
    }

    /// Milliseconds since the trace began, so a slow paste shows which step took the time.
    mutating func mark(_ step: String) {
        let elapsed = ContinuousClock.now - startedAt
        let milliseconds = elapsed.components.seconds * 1_000 + elapsed.components.attoseconds / 1_000_000_000_000_000
        add("t.\(step)", "\(milliseconds)ms")
    }

    var summary: String {
        fields
            .map { "\($0.0)=\($0.1)" }
            .joined(separator: "; ")
    }
}

private struct FocusedTextTarget {
    private let element: AXUIElement
    private let initialValue: String?
    private let initialSelectedRange: NSRange?

    static func current(trace: inout PasteInjectionTrace) -> FocusedTextTarget? {
        let app = NSWorkspace.shared.frontmostApplication
        trace.add("frontApp", app?.localizedName ?? "unknown")
        trace.add("frontBundle", app?.bundleIdentifier ?? "unknown")
        if let processIdentifier = app?.processIdentifier {
            trace.add("frontPID", "\(processIdentifier)")
        }

        let system = AXUIElementCreateSystemWide()
        let focusedElementResult = copyAttribute(system, kAXFocusedUIElementAttribute)
        trace.add("focusedElementResult", focusedElementResult.result.debugDescription)
        guard let focusedElement = focusedElementResult.value,
              CFGetTypeID(focusedElement) == AXUIElementGetTypeID() else {
            trace.add("focusedElementType", "unavailable")
            return nil
        }

        let element = unsafeDowncast(focusedElement, to: AXUIElement.self)
        let role = stringAttribute(element, kAXRoleAttribute)
        let subrole = stringAttribute(element, kAXSubroleAttribute)
        trace.add("role", role.value ?? "unknown")
        trace.add("roleResult", role.result.debugDescription)
        trace.add("subrole", subrole.value ?? "unknown")
        trace.add("subroleResult", subrole.result.debugDescription)

        let initialValueResult = stringAttribute(element, kAXValueAttribute)
        trace.add("initialValueResult", initialValueResult.result.debugDescription)
        if let value = initialValueResult.value {
            trace.add("initialValueUTF16", "\(value.utf16.count)")
        }

        let selectedRangeResult = selectedTextRange(element)
        trace.add("initialSelectionResult", selectedRangeResult.result.debugDescription)
        if let range = selectedRangeResult.value {
            trace.add("initialSelection", "\(range.location):\(range.length)")
        }

        return FocusedTextTarget(
            element: element,
            initialValue: initialValueResult.value,
            initialSelectedRange: selectedRangeResult.value
        )
    }

    func recordPostPasteState(expectedText text: String, trace: inout PasteInjectionTrace) {
        guard let initialValue else {
            trace.add("verification", "initialValueUnavailable")
            return
        }

        let currentValueResult = Self.stringAttribute(element, kAXValueAttribute)
        trace.add("postValueResult", currentValueResult.result.debugDescription)
        guard let currentValue = currentValueResult.value else {
            trace.add("verification", "currentValueUnavailable")
            return
        }

        trace.add("postValueUTF16", "\(currentValue.utf16.count)")
        trace.add("postValueChanged", currentValue == initialValue ? "false" : "true")
        if let expectedValue = expectedValue(inserting: text) {
            trace.add("expectedValueAvailable", "true")
            trace.add("matchesExpectedValue", currentValue == expectedValue ? "true" : "false")
        } else {
            trace.add("expectedValueAvailable", "false")
            trace.add("containsInsertedText", currentValue != initialValue && currentValue.contains(text) ? "true" : "false")
        }
    }

    private func expectedValue(inserting text: String) -> String? {
        guard let initialValue, let initialSelectedRange else {
            return nil
        }

        return TextInsertionPolicy.replacingText(
            in: initialValue,
            selectedUTF16Range: initialSelectedRange,
            with: text
        )
    }

    private static func copyAttribute(_ element: AXUIElement, _ attribute: String) -> (value: AnyObject?, result: AXError) {
        var value: AnyObject?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return (result == .success ? value : nil, result)
    }

    private static func stringAttribute(_ element: AXUIElement, _ attribute: String) -> (value: String?, result: AXError) {
        let result = copyAttribute(element, attribute)
        return (result.value as? String, result.result)
    }

    private static func selectedTextRange(_ element: AXUIElement) -> (value: NSRange?, result: AXError) {
        let result = copyAttribute(element, kAXSelectedTextRangeAttribute)
        guard let value = result.value,
              CFGetTypeID(value) == AXValueGetTypeID() else {
            return (nil, result.result)
        }

        let axValue = unsafeDowncast(value, to: AXValue.self)
        guard AXValueGetType(axValue) == .cfRange else {
            return (nil, result.result)
        }

        var range = CFRange()
        guard AXValueGetValue(axValue, .cfRange, &range) else {
            return (nil, result.result)
        }
        return (NSRange(location: range.location, length: range.length), result.result)
    }
}

private extension AXError {
    var debugDescription: String {
        switch self {
        case .success:
            "success"
        case .failure:
            "failure"
        case .illegalArgument:
            "illegalArgument"
        case .invalidUIElement:
            "invalidUIElement"
        case .invalidUIElementObserver:
            "invalidUIElementObserver"
        case .cannotComplete:
            "cannotComplete"
        case .attributeUnsupported:
            "attributeUnsupported"
        case .actionUnsupported:
            "actionUnsupported"
        case .notificationUnsupported:
            "notificationUnsupported"
        case .notImplemented:
            "notImplemented"
        case .notificationAlreadyRegistered:
            "notificationAlreadyRegistered"
        case .notificationNotRegistered:
            "notificationNotRegistered"
        case .apiDisabled:
            "apiDisabled"
        case .noValue:
            "noValue"
        case .parameterizedAttributeUnsupported:
            "parameterizedAttributeUnsupported"
        case .notEnoughPrecision:
            "notEnoughPrecision"
        @unknown default:
            "unknown(\(rawValue))"
        }
    }
}

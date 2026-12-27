import Foundation

/// Whether the receiver's current focus can take pasted text, and which app holds it. The receiver
/// works it out from the accessibility tree; phones only ever see the result.
public struct DeliveryTarget: Codable, Equatable, Sendable {
    public enum State: String, Codable, Sendable {
        /// The screen is locked, so nothing can be pasted.
        case locked
        /// The focus is a password field, or secure input is on.
        case secureField
        /// The focus is a text input.
        case editable
        /// The focus can be read and is not a text input.
        case notEditable
        /// The focus cannot be read (the app exposes no accessibility tree, or it is still building one).
        case unknown
    }

    public let state: State
    public let appName: String?
    public let bundleIdentifier: String?

    public init(state: State, appName: String?, bundleIdentifier: String?) {
        self.state = state
        self.appName = appName
        self.bundleIdentifier = bundleIdentifier
    }

    /// The app a sent text went to, for the delivered notice and the history. It is named even when
    /// the focus was not in a text field: the person was told before sending. Nil when the receiver
    /// is locked, with nothing in front to paste into, or reports no app.
    public var deliveredAppName: String? {
        switch state {
        case .locked: nil
        case .editable, .unknown, .notEditable, .secureField: appName.flatMap { $0.isEmpty ? nil : $0 }
        }
    }
}

/// What the receiver read about the focused element, before any judgement.
public struct DeliveryTargetFacts: Equatable, Sendable {
    public enum Engine: String, Sendable {
        case native
        /// Chromium or Electron: once its accessibility tree is on, a readable focus without an
        /// editable ancestor is reliably not a text input.
        case chromium
    }

    public var engine: Engine
    public var screenLocked: Bool
    public var secureInput: Bool
    /// nil when the app reports no focused element.
    public var role: String?
    public var subrole: String?
    public var valueSettable: Bool
    public var hasSelectedTextRange: Bool
    public var hasEditableAncestor: Bool
    /// The focus is a web page or something in one. Browser engines say exactly what has the focus.
    public var isInWebContent: Bool

    public init(
        engine: Engine = .native,
        screenLocked: Bool = false,
        secureInput: Bool = false,
        role: String? = nil,
        subrole: String? = nil,
        valueSettable: Bool = false,
        hasSelectedTextRange: Bool = false,
        hasEditableAncestor: Bool = false,
        isInWebContent: Bool = false
    ) {
        self.engine = engine
        self.screenLocked = screenLocked
        self.secureInput = secureInput
        self.role = role
        self.subrole = subrole
        self.valueSettable = valueSettable
        self.hasSelectedTextRange = hasSelectedTextRange
        self.hasEditableAncestor = hasEditableAncestor
        self.isInWebContent = isInWebContent
    }
}

public enum DeliveryTargetClassifier {
    static let textRoles: Set<String> = ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"]
    static let windowRoles: Set<String> = ["AXWindow", "AXApplication"]
    /// Roles that say nothing on their own in native apps: a custom-drawn view often reports one of
    /// these and still takes typing. In web content they are plain page areas.
    public static let opaqueRoles: Set<String> = ["AXGroup", "AXUnknown", "AXScrollArea"]

    public static func state(for facts: DeliveryTargetFacts) -> DeliveryTarget.State {
        if facts.screenLocked { return .locked }
        if facts.subrole == "AXSecureTextField" || facts.secureInput { return .secureField }
        guard let role = facts.role else { return .unknown }
        // Custom-drawn apps (Zed, Qt apps such as PixPin) report only their window as focused even
        // while a text area takes typing: they do not say which control has the focus.
        if windowRoles.contains(role) { return .unknown }
        if textRoles.contains(role) || facts.hasEditableAncestor { return .editable }
        if facts.valueSettable && facts.hasSelectedTextRange { return .editable }
        // A page that is editable as a whole (design mode).
        if role == "AXWebArea" && facts.valueSettable { return .editable }
        if facts.engine == .native && !facts.isInWebContent && opaqueRoles.contains(role) { return .unknown }
        return .notEditable
    }
}

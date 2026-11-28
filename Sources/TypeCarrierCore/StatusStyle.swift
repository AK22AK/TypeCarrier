import SwiftUI

/// The one set of status levels every screen uses, on iOS and macOS (Android mirrors it in
/// `ui/StatusStyle.kt`). Pick the level by what the person can do about it:
///
/// - `ok`: working (connected, can receive, check passed). Green check mark.
/// - `inProgress`: searching, connecting, queued, sending. Blue; a breathing dot or a spinner.
/// - `info`: neutral explanation or guidance. Secondary text, no color.
/// - `warning`: did not work this time but can be retried, or only partly works. Orange mark;
///   an explanation goes in a `StatusNote` without its own icon or a second retry button.
/// - `error`: nothing works until the person deals with it (receiver unavailable, a blocking
///   check, input that is not allowed, storage that cannot be written). Red.
///
/// Orange is only for warnings, never for something still in progress.
public enum StatusLevel: Sendable {
    case ok
    case inProgress
    case info
    case warning
    case error

    public var color: Color {
        switch self {
        case .ok: Self.softGreen
        case .inProgress: Self.softBlue
        case .info: .secondary
        case .warning: Self.warningOrange
        case .error: .red
        }
    }

    // Soft by default: status colors are a little less saturated than the system ones so they
    // read without shouting. Only errors, which must stand out, keep the system red. Android
    // uses the same values (ui/StatusStyle.kt).
    public static let softGreen = Color(red: 0x52 / 255, green: 0xB8 / 255, blue: 0x6E / 255)
    public static let softBlue = Color(red: 0x5B / 255, green: 0x9B / 255, blue: 0xE6 / 255)
    public static let warningOrange = Color(red: 0xED / 255, green: 0x99 / 255, blue: 0x3D / 255)

    /// The filled circle mark shown next to a status, or nil where the level has no mark
    /// (in-progress uses a breathing dot or a spinner instead).
    public var symbolName: String? {
        switch self {
        case .ok: "checkmark.circle.fill"
        case .warning: "exclamationmark.circle.fill"
        case .error: "xmark.circle.fill"
        case .inProgress, .info: nil
        }
    }
}

public extension SelfCheckSeverity {
    var statusLevel: StatusLevel {
        switch self {
        case .ok: .ok
        case .warning: .warning
        case .blocking: .error
        case .unknown: .info
        }
    }

    var symbolName: String {
        statusLevel.symbolName ?? "questionmark.circle.fill"
    }
}

public extension CarrierRecord.Status {
    /// How a sent record's status reads on the phones (Android mirrors this). Queued and sent last
    /// only seconds, so both read "发送中"; a paste result never comes back to the phone, so every
    /// delivered record reads "已送达".
    var senderLabel: String {
        switch self {
        case .draft: "草稿"
        case .queued, .sent: CarrierCopy.Sender.recordSending
        case .failed: CarrierCopy.Sender.recordFailed
        case .received, .pastePosted, .pasteUnverified, .pasteFailed: CarrierCopy.Sender.deliveryReceived
        }
    }

    /// The tag a sent record shows in a list, or nil when it needs none (delivered, draft).
    var senderTagLevel: StatusLevel? {
        switch self {
        case .queued, .sent: .inProgress
        case .failed: .warning
        case .draft, .received, .pastePosted, .pasteUnverified, .pasteFailed: nil
        }
    }
}

/// The explanation under a status that already shows its mark: one line, at most two, left
/// aligned, in the level's color on a lightly tinted glass. No icon and no button: the status
/// above carries the mark and the action.
public struct StatusNote: View {
    let text: String
    let level: StatusLevel
    let cornerRadius: CGFloat

    public init(_ text: String, level: StatusLevel = .warning, cornerRadius: CGFloat = 18) {
        self.text = text
        self.level = level
        self.cornerRadius = cornerRadius
    }

    // The secondary text size of each platform: footnote on iOS, callout (12 pt) on macOS.
    #if os(macOS)
    private static let font = Font.callout
    #else
    private static let font = Font.footnote
    #endif

    public var body: some View {
        Text(text)
            .font(Self.font)
            .foregroundStyle(level.color)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(Surface(color: level.color, cornerRadius: cornerRadius))
    }
}

/// A short status label on the trailing side of a list row: a small capsule in the level's color
/// on a light tint of it. Rows that need no status (a delivered record) show none.
public struct StatusTag: View {
    let text: String
    let level: StatusLevel

    public init(_ text: String, level: StatusLevel) {
        self.text = text
        self.level = level
    }

    public var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(level.color)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(level.color.opacity(0.12), in: Capsule())
    }
}

/// The note's background follows each platform's cards: tinted glass on iOS, where cards are
/// glass; a flat tint on macOS, where management cards are flat fills.
private struct Surface: ViewModifier {
    let color: Color
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        #if os(macOS)
        content.background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: cornerRadius))
        #else
        content.glassEffect(.regular.tint(color.opacity(0.12)), in: .rect(cornerRadius: cornerRadius))
        #endif
    }
}

/// The circle mark for a level that has one, in its color.
public struct StatusMark: View {
    let level: StatusLevel
    let size: CGFloat

    public init(_ level: StatusLevel, size: CGFloat = 14) {
        self.level = level
        self.size = size
    }

    public var body: some View {
        if let symbolName = level.symbolName {
            Image(systemName: symbolName)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(level.color)
        }
    }
}

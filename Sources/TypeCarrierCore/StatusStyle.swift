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
        case .ok: .green
        case .inProgress: .blue
        case .info: .secondary
        case .warning: .orange
        case .error: .red
        }
    }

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
    private static let font = Font.callout.weight(.medium)
    #else
    private static let font = Font.footnote.weight(.medium)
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
            .glassEffect(.regular.tint(level.color.opacity(0.14)), in: .rect(cornerRadius: cornerRadius))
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

import Foundation

/// The editor text kept on disk so it is back in the editor after the app is killed or crashes.
///
/// It is not a draft: it is never listed and never counts toward the draft limit. It always
/// mirrors the editor, so an empty editor leaves no file behind.
public final class EditorAutosaveStore {
    /// The text last written, or found on disk at launch; empty when there is none.
    public private(set) var savedText: String

    private let fileURL: URL
    private let writer: (Data, URL) throws -> Void

    public convenience init(fileURL: URL) {
        self.init(fileURL: fileURL) { data, url in
            try data.write(to: url, options: .atomic)
        }
    }

    init(fileURL: URL, writer: @escaping (Data, URL) throws -> Void) {
        self.fileURL = fileURL
        self.writer = writer
        // An unreadable file is treated as empty: nothing to restore is better than failing launch.
        savedText = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
    }

    /// Writes the text unless it is what was last written. Returns whether the file changed.
    @discardableResult
    public func save(_ text: String) throws -> Bool {
        guard text != savedText else { return false }

        if text.isEmpty {
            if FileManager.default.fileExists(atPath: fileURL.path) {
                try FileManager.default.removeItem(at: fileURL)
            }
        } else {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try writer(Data(text.utf8), fileURL)
        }
        savedText = text
        return true
    }
}

/// When the editor text is written while it keeps changing. Leaving the editor, being
/// interrupted and going to the background save at once and do not go through this.
///
/// A save is due once the text has not changed for `idle`, and at the latest `maxInterval` after
/// the first change since the last save, so a long dictation is still saved along the way. An
/// emptied editor (sent, saved as a draft, cleared) is saved at once, so a sent text never comes
/// back after a crash.
public struct EditorAutosaveSchedule: Sendable {
    private let idle: TimeInterval
    private let maxInterval: TimeInterval
    private var firstUnsavedChangeAt: Date?

    public init(
        idle: Duration = CarrierTiming.editorAutosaveIdle,
        maxInterval: Duration = CarrierTiming.editorAutosaveMaxInterval
    ) {
        self.idle = idle.timeInterval
        self.maxInterval = maxInterval.timeInterval
    }

    /// Records a change to `text` at `now` and returns when to save if nothing else changes.
    public mutating func saveDeadline(afterChangeTo text: String, at now: Date) -> Date {
        if text.isEmpty {
            return now
        }

        let first = firstUnsavedChangeAt ?? now
        firstUnsavedChangeAt = first
        return min(now.addingTimeInterval(idle), first.addingTimeInterval(maxInterval))
    }

    public mutating func didSave() {
        firstUnsavedChangeAt = nil
    }
}

private extension Duration {
    var timeInterval: TimeInterval {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

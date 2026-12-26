import Foundation

/// What happens to the text already in the editor when a draft or a sent record is put into it
/// (docs/ui-guidelines.md, 草稿和历史的操作).
public enum EditorRecordLoad {
    /// Whether the person has to choose between saving the editor text as a draft and appending.
    /// Any text counts, also one that was only loaded: replacing what is on screen unasked looks
    /// like losing it.
    ///
    /// - Parameter isSending: the editor text is on its way, so its history record already keeps it.
    public static func asksFirst(editorText: String, loading text: String, isSending: Bool) -> Bool {
        CarrierPayload.hasContent(editorText) && editorText != text && !isSending
    }

    /// The editor text as a draft. One that came from a draft and was not changed goes back as it was.
    public static func draft(editorText: String, origin: CarrierRecord?, now: Date = Date()) -> CarrierRecord {
        if let origin, origin.kind == .draft, origin.text == editorText { return origin }
        return CarrierRecord(kind: .draft, status: .draft, text: editorText, createdAt: now, updatedAt: now, detail: "已保存草稿")
    }

    /// `text` on a line of its own after `editorText`.
    public static func appending(_ text: String, to editorText: String) -> String {
        editorText.isEmpty || editorText.hasSuffix("\n") ? editorText + text : editorText + "\n" + text
    }
}

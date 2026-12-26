package org.typecarrier.android.domain

import java.time.Instant
import java.util.UUID

/**
 * What happens to the text already in the editor when a draft or a sent record is put into it.
 * Same rules as `EditorRecordLoad.swift` (docs/ui-guidelines.md, 草稿和历史的操作).
 */
object EditorRecordLoad {
    /**
     * Whether the person has to choose what happens to the editor text. Any text counts, also one
     * that was only loaded: replacing what is on screen unasked looks like losing it.
     *
     * [isSending]: the editor text is on its way, so its history record already keeps it.
     */
    fun asksFirst(editorText: String, loading: String, isSending: Boolean): Boolean =
        CarrierPayloadPolicy.hasContent(editorText) && editorText != loading && !isSending

    /** The editor text as a draft. One that came from a draft and was not changed goes back as it was. */
    fun draft(editorText: String, origin: AndroidCarrierRecord?, now: Instant = Instant.now()): AndroidCarrierRecord {
        if (origin != null && origin.kind == AndroidRecordKind.Draft && origin.text == editorText) return origin
        return AndroidCarrierRecord(
            id = UUID.randomUUID().toString(),
            kind = AndroidRecordKind.Draft,
            status = AndroidRecordStatus.Draft,
            text = editorText,
            createdAt = now.toString(),
            updatedAt = now.toString(),
            detail = "已保存草稿",
        )
    }

    /** [text] on a line of its own after [editorText]. */
    fun appending(text: String, editorText: String): String =
        if (editorText.isEmpty() || editorText.endsWith("\n")) editorText + text else "$editorText\n$text"
}

package org.typecarrier.android.storage

import java.io.File

/**
 * The editor text kept on disk so it is back in the editor after the app is killed or crashes;
 * same rule as iOS.
 *
 * It is not a draft: it is never listed and never counts toward the draft limit. It always
 * mirrors the editor, so an empty editor leaves no file behind.
 */
class AndroidEditorAutosaveStore(
    private val file: File,
    private val writer: (File, String) -> Unit = ::writeAtomically,
) {
    /** The text last written, or found on disk at launch; empty when there is none. */
    var savedText: String = runCatching { if (file.exists()) file.readText() else "" }.getOrDefault("")
        private set

    /** Writes [text] unless it is what was last written. Returns whether the file changed. */
    fun save(text: String): Boolean {
        if (text == savedText) {
            return false
        }
        if (text.isEmpty()) {
            if (file.exists() && !file.delete()) {
                throw java.io.IOException("Could not delete ${file.name}")
            }
        } else {
            writer(file, text)
        }
        savedText = text
        return true
    }

    private companion object {
        /** Write to a temporary file and rename, so a crash mid-write never leaves half a text. */
        fun writeAtomically(file: File, text: String) {
            file.parentFile?.mkdirs()
            val temporary = File(file.parentFile, "${file.name}.tmp")
            temporary.writeText(text)
            if (!temporary.renameTo(file)) {
                temporary.delete()
                throw java.io.IOException("Could not replace ${file.name}")
            }
        }
    }
}

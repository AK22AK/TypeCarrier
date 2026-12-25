package org.typecarrier.android.storage

import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class AndroidEditorAutosaveStoreTest {
    @get:Rule
    val temporaryFolder = TemporaryFolder()

    @Test
    fun savedTextComesBackOnNextLaunch() {
        val file = temporaryFolder.newFile("editor.txt").also(File::delete)
        assertEquals("", AndroidEditorAutosaveStore(file).savedText)

        AndroidEditorAutosaveStore(file).save("半句话\n第二行")

        assertEquals("半句话\n第二行", AndroidEditorAutosaveStore(file).savedText)
    }

    @Test
    fun emptyTextRemovesTheFile() {
        val file = temporaryFolder.newFile("editor.txt").also(File::delete)
        val store = AndroidEditorAutosaveStore(file)
        store.save("已发送")

        store.save("")

        assertFalse(file.exists())
        assertEquals("", AndroidEditorAutosaveStore(file).savedText)
    }

    @Test
    fun unchangedTextIsNotWrittenAgain() {
        val file = temporaryFolder.newFile("editor.txt").also(File::delete)
        var writes = 0
        val store = AndroidEditorAutosaveStore(file) { target, text ->
            writes += 1
            target.writeText(text)
        }

        assertTrue(store.save("abc"))
        assertFalse(store.save("abc"))
        assertFalse(AndroidEditorAutosaveStore(file).save("abc"))
        assertEquals(1, writes)
    }

    @Test
    fun failedWriteIsRetriedOnNextSave() {
        val file = temporaryFolder.newFile("editor.txt").also(File::delete)
        var fails = true
        val store = AndroidEditorAutosaveStore(file) { target, text ->
            if (fails) throw java.io.IOException("disk full")
            target.writeText(text)
        }

        runCatching { store.save("abc") }
        fails = false

        assertTrue(store.save("abc"))
        assertEquals("abc", AndroidEditorAutosaveStore(file).savedText)
    }
}

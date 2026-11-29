package org.typecarrier.android.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DeviceNameEditTest {
    @Test
    fun untouchedSystemNameSavesNothing() {
        assertNull(DeviceNameEdit.nameToSave("  OPPO Find  ", customName = "", systemName = "OPPO Find"))
    }

    @Test
    fun newNameBecomesCustom() {
        assertEquals("书房手机", DeviceNameEdit.nameToSave(" 书房手机 ", customName = "", systemName = "OPPO Find"))
    }

    @Test
    fun blankDraftGoesBackToSystemName() {
        assertEquals("", DeviceNameEdit.nameToSave("  ", customName = "书房手机", systemName = "OPPO Find"))
    }

    @Test
    fun unchangedCustomNameSavesNothing() {
        assertNull(DeviceNameEdit.nameToSave("书房手机", customName = "书房手机", systemName = "OPPO Find"))
    }

    @Test
    fun choosingTheSystemNameSavesItAsTheSystemName() {
        assertEquals("", DeviceNameEdit.nameToSave("OPPO Find", customName = "书房手机", systemName = "OPPO Find", systemSelected = true))
    }

    @Test
    fun typingTheSystemNameOverACustomNameKeepsItCustom() {
        assertEquals("OPPO Find", DeviceNameEdit.nameToSave("OPPO Find", customName = "书房手机", systemName = "OPPO Find"))
    }
}

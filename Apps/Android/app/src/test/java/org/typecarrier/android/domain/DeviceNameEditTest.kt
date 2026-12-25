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

    @Test
    fun namesAreHeldToSixtyThreeBytesWithoutSplittingCharacters() {
        val long = "书".repeat(30)
        assertEquals(true, DeviceNameLimit.exceeds(long))
        assertEquals("书".repeat(21), DeviceNameLimit.limited(long))
        assertEquals(false, DeviceNameLimit.exceeds("a".repeat(63)))
        assertEquals("a".repeat(62), DeviceNameLimit.limited("a".repeat(62) + "书"))
        assertEquals("🙂".repeat(15), DeviceNameLimit.clipped("🙂".repeat(20)))
        assertEquals("书".repeat(21), DeviceNameEdit.nameToSave("书".repeat(25), customName = "", systemName = "OPPO"))
    }

    @Test
    fun pickingALongSystemNameStillCountsAsTheSystemName() {
        assertEquals("", DeviceNameEdit.nameToSave("书".repeat(25), customName = "Work", systemName = "书".repeat(25), systemSelected = true))
    }

    @Test
    fun twoLineNameKeepsTheStartAndTheEnd() {
        val one: (String) -> Boolean = { it.length <= 10 }
        val two: (String) -> Boolean = { it.length <= 20 }
        assertEquals("short name", DeviceNameLimit.twoLineHeadAndTail("short name", two, one))
        assertEquals("abcdefghij\n… 23456789", DeviceNameLimit.twoLineHeadAndTail("abcdefghij-middle-part-0123456789", two, one))
        assertEquals("Design\n… debug", DeviceNameLimit.twoLineHeadAndTail("Design Team Room MacBook Pro debug", two, one))
    }
}

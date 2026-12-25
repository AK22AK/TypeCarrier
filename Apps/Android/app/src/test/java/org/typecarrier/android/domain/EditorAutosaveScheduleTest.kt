package org.typecarrier.android.domain

import org.junit.Assert.assertEquals
import org.junit.Test

class EditorAutosaveScheduleTest {
    private val start = 1_000_000L

    @Test
    fun saveIsDueAfterTheTextStopsChanging() {
        val schedule = EditorAutosaveSchedule(idleMillis = 3_000, maxIntervalMillis = 30_000)

        assertEquals(start + 3_000, schedule.saveDeadline(afterChangeTo = "a", nowMillis = start))
        assertEquals(start + 5_000, schedule.saveDeadline(afterChangeTo = "ab", nowMillis = start + 2_000))
    }

    @Test
    fun textThatKeepsChangingIsSavedAtTheLongestInterval() {
        val schedule = EditorAutosaveSchedule(idleMillis = 3_000, maxIntervalMillis = 30_000)
        schedule.saveDeadline(afterChangeTo = "a", nowMillis = start)

        assertEquals(start + 30_000, schedule.saveDeadline(afterChangeTo = "ab", nowMillis = start + 29_000))

        schedule.didSave()
        assertEquals(start + 34_000, schedule.saveDeadline(afterChangeTo = "abc", nowMillis = start + 31_000))
    }

    @Test
    fun emptiedEditorIsSavedAtOnce() {
        val schedule = EditorAutosaveSchedule(idleMillis = 3_000, maxIntervalMillis = 30_000)
        schedule.saveDeadline(afterChangeTo = "a", nowMillis = start)

        assertEquals(start + 1_000, schedule.saveDeadline(afterChangeTo = "", nowMillis = start + 1_000))
    }

    @Test
    fun defaultTimingMatchesTheSharedConfig() {
        val schedule = EditorAutosaveSchedule()

        assertEquals(start + 3_000, schedule.saveDeadline(afterChangeTo = "a", nowMillis = start))
        assertEquals(start + 30_000, schedule.saveDeadline(afterChangeTo = "ab", nowMillis = start + 28_000))
    }
}

package org.typecarrier.android.domain

import org.typecarrier.android.config.CarrierTiming

/**
 * When the editor text is written while it keeps changing; same rule as iOS. Leaving the editor,
 * being interrupted and going to the background save at once and do not go through this.
 *
 * A save is due once the text has not changed for [idleMillis], and at the latest [maxIntervalMillis]
 * after the first change since the last save, so a long dictation is still saved along the way. An
 * emptied editor (sent, saved as a draft, cleared) is saved at once, so a sent text never comes
 * back after a crash.
 */
class EditorAutosaveSchedule(
    private val idleMillis: Long = CarrierTiming.EDITOR_AUTOSAVE_IDLE_MILLIS,
    private val maxIntervalMillis: Long = CarrierTiming.EDITOR_AUTOSAVE_MAX_INTERVAL_MILLIS,
) {
    private var firstUnsavedChangeAtMillis: Long? = null

    /** Records a change to [afterChangeTo] at [nowMillis] and returns when to save if nothing else changes. */
    fun saveDeadline(afterChangeTo: String, nowMillis: Long): Long {
        if (afterChangeTo.isEmpty()) {
            return nowMillis
        }
        val first = firstUnsavedChangeAtMillis ?: nowMillis
        firstUnsavedChangeAtMillis = first
        return minOf(nowMillis + idleMillis, first + maxIntervalMillis)
    }

    fun didSave() {
        firstUnsavedChangeAtMillis = null
    }
}

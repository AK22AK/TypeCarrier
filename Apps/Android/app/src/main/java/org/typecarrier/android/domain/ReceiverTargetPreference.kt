package org.typecarrier.android.domain

/**
 * Same rule as iOS `ReceiverTargetSelection`: until the person picks a receiver or sends in this
 * session, the connected receiver they used most recently is the target. Receivers never used fall
 * back to the earliest connected. Keys are stable receiver IDs; usage times are epoch millis.
 */
object ReceiverTargetPreference {
    const val MAX_ENTRIES = 32

    /** The most recently used candidate; ties (including never used) go to the earliest in the list. */
    fun <T> mostRecentlyUsed(candidates: List<T>, lastUsed: Map<String, Long>, key: (T) -> String): T? =
        candidates.fold(null as T?) { best, candidate ->
            if (best == null || usedAt(candidate, lastUsed, key) > usedAt(best, lastUsed, key)) candidate else best
        }

    fun <T> usedAt(candidate: T, lastUsed: Map<String, Long>, key: (T) -> String): Long =
        lastUsed[key(candidate)] ?: Long.MIN_VALUE

    /** [lastUsed] with [receiverKey] used at [atMillis], keeping only the most recent entries. */
    fun recorded(lastUsed: Map<String, Long>, receiverKey: String, atMillis: Long): Map<String, Long> =
        (lastUsed + (receiverKey to atMillis)).entries
            .sortedByDescending { it.value }
            .take(MAX_ENTRIES)
            .associate { it.key to it.value }
}

/**
 * Same rule as iOS `SendTargetConfirmation`: with at least two receivers connected, a send first
 * asks which one it goes to when the target was not confirmed recently (the first send after
 * launch, after [idleMillis] without sending or picking, after the target changed on its own, or
 * after another receiver connected). Times come from a monotonic clock, in millis.
 */
class SendTargetConfirmation(private val idleMillis: Long) {
    private var lastConfirmedAt: Long? = null
    private var confirmedTargetID: String? = null
    private var confirmedReceiverIDs: Set<String> = emptySet()

    fun needsConfirmation(receiverIDs: List<String>, targetID: String, nowMillis: Long): Boolean {
        val receivers = receiverIDs.toSet()
        if (receivers.size < 2) return false
        val confirmedAt = lastConfirmedAt ?: return true
        if (nowMillis - confirmedAt >= idleMillis) return true
        // The confirmed target itself connecting later (picked while it was still connecting) is no surprise.
        return targetID != confirmedTargetID || !confirmedReceiverIDs.containsAll(receivers - targetID)
    }

    /** The person sent to, or picked, [targetID] while [receiverIDs] were connected. */
    fun confirm(targetID: String, receiverIDs: List<String>, nowMillis: Long) {
        lastConfirmedAt = nowMillis
        confirmedTargetID = targetID
        confirmedReceiverIDs = receiverIDs.toSet()
    }
}

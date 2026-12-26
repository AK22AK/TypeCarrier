package org.typecarrier.android.domain

/**
 * Same rule as iOS `ReceiverOrder`: the person's order of receivers, first is preferred. The target
 * is always the first connected one. Holds stable receiver IDs.
 *
 * Only a manual pick changes the order between receivers: connecting, dropping and sending do not.
 * A pick says "this one rather than the others I could have picked", so it moves ahead of the
 * receivers connected at that moment only; one that was not connected keeps its place.
 */
object ReceiverOrder {
    /** Receivers seen for the first time go last, in the order given. */
    fun adding(order: List<String>, ids: List<String>): List<String> = (order + ids).distinct()

    fun picking(order: List<String>, id: String, connectedIDs: List<String>): List<String> {
        val known = adding(order, listOf(id) + connectedIDs)
        val current = known.indexOf(id)
        val first = known.indexOfFirst { it != id && it in connectedIDs }
        if (first < 0 || first > current) return known
        return known.toMutableList().apply {
            removeAt(current)
            add(first, id)
        }
    }

    /** The candidate that comes first in [order]; ones not in it come last, in the order given. */
    fun <T> first(candidates: List<T>, order: List<String>, key: (T) -> String): T? =
        candidates.minByOrNull { candidate -> order.indexOf(key(candidate)).let { if (it < 0) Int.MAX_VALUE else it } }
}

/**
 * Same rule as iOS `SendTargetConfirmation`: with at least two receivers connected, a send first
 * asks which one it goes to when the target was not confirmed recently (the first send after
 * launch, after [idleMillis] without sending or picking, when the target is not the confirmed one,
 * or after another receiver connected). With one connected it asks only when that is not the
 * confirmed one: it may be standing in for it. Times come from a monotonic clock, in millis.
 */
class SendTargetConfirmation(private val idleMillis: Long) {
    enum class Reason { FirstSend, Idle, TargetChanged, NewReceiver }

    private var lastConfirmedAt: Long? = null
    private var confirmedTargetID: String? = null
    private var confirmedReceiverIDs: Set<String> = emptySet()

    /** Why this send should ask first, or null when it can go. */
    fun reasonToAsk(receiverIDs: List<String>, targetID: String, nowMillis: Long): Reason? {
        val receivers = receiverIDs.toSet()
        val confirmedAt = lastConfirmedAt ?: return if (receivers.size >= 2) Reason.FirstSend else null
        if (targetID != confirmedTargetID) return Reason.TargetChanged
        if (receivers.size < 2) return null
        if (nowMillis - confirmedAt >= idleMillis) return Reason.Idle
        // The confirmed target itself connecting later (picked while it was still connecting) is no surprise.
        return if (confirmedReceiverIDs.containsAll(receivers - targetID)) null else Reason.NewReceiver
    }

    /** The person sent to, or picked, [targetID] while [receiverIDs] were connected. */
    fun confirm(targetID: String, receiverIDs: List<String>, nowMillis: Long) {
        lastConfirmedAt = nowMillis
        confirmedTargetID = targetID
        confirmedReceiverIDs = receiverIDs.toSet()
    }
}

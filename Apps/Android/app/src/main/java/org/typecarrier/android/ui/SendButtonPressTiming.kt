package org.typecarrier.android.ui

/**
 * How long a press on the send button means what, when "长按发送并回车" is on. A short tap
 * sends without Return; a press held past [HOLD_ARMED_MILLIS] can no longer send that way
 * (releasing it cancels), and one held to [RETURN_READY_MILLIS] sends with Return on release.
 * The gap is the safety zone: a long press that falls short sends nothing rather than the
 * wrong thing.
 *
 * Mirrors `SendButtonPressTiming` in TypeCarrierCore (Swift); keep both in step.
 */
object SendButtonPressTiming {
    /** From here on the press is a long press: the hold fill starts and releasing cancels. */
    const val HOLD_ARMED_MILLIS = 300L

    /** The hold fill completes and the bubble shows: releasing now sends with Return. */
    const val RETURN_READY_MILLIS = 1_000L
}

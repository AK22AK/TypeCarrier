package org.typecarrier.android.ui

/**
 * How long a press on the send button means what, when the long-press gesture is chosen. A short
 * tap sends without Return; a press held past [HOLD_ARMED_MILLIS] can no longer send that way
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

/**
 * How far a slide down from the send button means what, in dp, when the swipe-down gesture is
 * chosen. It looks exactly like the long press, only driven by distance instead of time, and
 * downward so the finger never covers the bubble above the button:
 * - Within [TAP_SLOP_DP] it is a tap and sends without Return.
 * - Past it the fill inside the button follows the finger frame by frame; releasing cancels.
 * - At [RETURN_READY_DP] the bubble shows; releasing sends with Return. It stays ready until the
 *   finger rises above [LEAVE_READY_DP], so a finger resting on the line does not flicker it.
 * Release always decides, never the crossing.
 *
 * Mirrors `SendButtonSwipeDistance` in TypeCarrierCore (Swift); keep both in step.
 */
object SendButtonSwipeDistance {
    /** Up to here a press is still a tap; past it, releasing no longer sends without Return. */
    const val TAP_SLOP_DP = 10f

    /** The fill completes and the bubble shows: releasing now sends with Return. */
    const val RETURN_READY_DP = 50f

    /** Once ready, the finger has to rise above this to leave ready again. */
    const val LEAVE_READY_DP = 40f

    /** Sideways drift allowed past the button's edge; generous, as a thumb swiping down arcs. */
    const val SIDE_SLOP_DP = 40f

    /** Upward drift allowed past the button's top. */
    const val UP_SLOP_DP = 24f

    /** The fill, 0..1, for a finger [downDp] below where it went down. */
    fun progress(downDp: Float): Float =
        ((downDp - TAP_SLOP_DP) / (RETURN_READY_DP - TAP_SLOP_DP)).coerceIn(0f, 1f)
}

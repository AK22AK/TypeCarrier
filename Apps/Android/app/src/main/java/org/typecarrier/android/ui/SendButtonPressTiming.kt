package org.typecarrier.android.ui

/**
 * How long a press on the send button means what. The send button only sends on a short tap;
 * a press held past [HOLD_ARMED_MILLIS] can never send (releasing it cancels), and one held to
 * [MENU_OPENS_MILLIS] opens the send-mode menu. The gap is the safety zone: a long press that
 * falls short must not send in the very mode the person was trying to switch away from.
 *
 * Mirrors `SendButtonPressTiming` in TypeCarrierCore (Swift); keep both in step.
 */
object SendButtonPressTiming {
    /** From here on the press is a long press: the button shows the hold ring and releasing cancels. */
    const val HOLD_ARMED_MILLIS = 300L

    /** The hold ring completes and the send-mode menu opens. */
    const val MENU_OPENS_MILLIS = 1_000L
}

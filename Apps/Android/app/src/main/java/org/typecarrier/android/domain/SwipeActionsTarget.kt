package org.typecarrier.android.domain

/** Where a row with swipe actions goes when the finger lifts. */
enum class SwipeActionsTarget {
    Closed,
    /** The actions stay in sight. */
    Open,
    /** The row leaves and its last action (delete) runs. */
    Through;

    companion object {
        /** Pulled past this much of its width, the row runs its last action. */
        const val THROUGH_FRACTION = 0.6f

        fun isThrough(revealed: Float, rowWidth: Float): Boolean = rowWidth > 0 && revealed > rowWidth * THROUGH_FRACTION

        /**
         * [revealed] is how far the row was pulled, [velocity] is positive while pulling further.
         * Only the distance can run the last action: a quick flick just opens the row, so it never deletes.
         */
        fun onRelease(revealed: Float, velocity: Float, rowWidth: Float, actionsWidth: Float, flingVelocity: Float): SwipeActionsTarget = when {
            isThrough(revealed, rowWidth) && velocity > -flingVelocity -> Through
            velocity > flingVelocity -> Open
            velocity < -flingVelocity -> Closed
            revealed > actionsWidth / 2 -> Open
            else -> Closed
        }
    }
}

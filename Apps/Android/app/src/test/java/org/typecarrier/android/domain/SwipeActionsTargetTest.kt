package org.typecarrier.android.domain

import org.junit.Assert.assertEquals
import org.junit.Test

class SwipeActionsTargetTest {
    private fun release(revealed: Float, velocity: Float = 0f) =
        SwipeActionsTarget.onRelease(revealed, velocity, rowWidth = 1000f, actionsWidth = 400f, flingVelocity = 300f)

    @Test
    fun onlyALongPullRunsTheLastAction() {
        assertEquals(SwipeActionsTarget.Open, release(500f))
        assertEquals(SwipeActionsTarget.Open, release(500f, velocity = 5000f))
        assertEquals(SwipeActionsTarget.Open, release(50f, velocity = 5000f))
        assertEquals(SwipeActionsTarget.Through, release(650f))
        assertEquals(SwipeActionsTarget.Closed, release(650f, velocity = -5000f))
    }

    @Test
    fun aShortPullSnapsToTheNearerSide() {
        assertEquals(SwipeActionsTarget.Closed, release(150f))
        assertEquals(SwipeActionsTarget.Open, release(250f))
        assertEquals(SwipeActionsTarget.Closed, release(400f, velocity = -5000f))
    }
}

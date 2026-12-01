package org.typecarrier.android.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.typecarrier.android.domain.SendWithReturnGesture

class SendButtonSwipeDistanceTest {
    @Test
    fun progressIsEmptyWithinTapSlopAndFullAtReturnReady() {
        assertEquals(0f, SendButtonSwipeDistance.progress(-20f), 0.0001f)
        assertEquals(0f, SendButtonSwipeDistance.progress(SendButtonSwipeDistance.TAP_SLOP_DP), 0.0001f)
        assertEquals(0.5f, SendButtonSwipeDistance.progress(30f), 0.0001f)
        assertEquals(1f, SendButtonSwipeDistance.progress(SendButtonSwipeDistance.RETURN_READY_DP), 0.0001f)
        assertEquals(1f, SendButtonSwipeDistance.progress(300f), 0.0001f)
    }

    @Test
    fun leavingReadyNeedsTheFingerAboveTheReadyLine() {
        assertTrue(SendButtonSwipeDistance.LEAVE_READY_DP < SendButtonSwipeDistance.RETURN_READY_DP)
        assertTrue(SendButtonSwipeDistance.LEAVE_READY_DP > SendButtonSwipeDistance.TAP_SLOP_DP)
    }

    @Test
    fun storageValuesMatchIOSAndFallBackToLongPress() {
        assertEquals("longPress", SendWithReturnGesture.LongPress.storageValue)
        assertEquals("swipeDown", SendWithReturnGesture.SwipeDown.storageValue)
        assertEquals(SendWithReturnGesture.SwipeDown, SendWithReturnGesture.fromStorage("swipeDown"))
        assertEquals(SendWithReturnGesture.LongPress, SendWithReturnGesture.fromStorage(null))
        assertEquals(SendWithReturnGesture.LongPress, SendWithReturnGesture.fromStorage("swipeUp"))
    }
}

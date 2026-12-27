package org.typecarrier.android.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ReceiverOrderTest {
    @Test
    fun firstFollowsTheOrderAndUnknownReceiversComeLast() {
        assertEquals("a", ReceiverOrder.first(listOf("x", "b", "a"), listOf("a", "b")) { it })
        assertEquals("x", ReceiverOrder.first(listOf("x", "y"), listOf("a")) { it })
        assertNull(ReceiverOrder.first(emptyList<String>(), listOf("a")) { it })
    }

    @Test
    fun newReceiversGoLast() {
        assertEquals(listOf("b", "a"), ReceiverOrder.adding(listOf("b"), listOf("a", "b")))
    }

    @Test
    fun pickMovesAheadOfConnectedReceiversOnly() {
        val order = listOf("a", "b", "c")
        assertEquals(listOf("a", "c", "b"), ReceiverOrder.picking(order, "c", listOf("b", "c")))
        assertEquals(listOf("c", "a", "b"), ReceiverOrder.picking(order, "c", listOf("a", "b", "c")))
        assertEquals(order, ReceiverOrder.picking(order, "b", listOf("b", "c")))
        assertEquals(order, ReceiverOrder.picking(order, "c", listOf("c")))
    }
}

class SendTargetConfirmationTest {
    @Test
    fun singleReceiverDoesNotAskOnTheFirstSend() {
        assertNull(SendTargetConfirmation(60).reasonToAsk(listOf("A"), "A", 0))
    }

    @Test
    fun firstSendWithSeveralReceiversAsksThenNotAgainUntilIdle() {
        val confirmation = SendTargetConfirmation(60)
        assertEquals(SendTargetConfirmation.Reason.FirstSend, confirmation.reasonToAsk(listOf("A", "B"), "A", 0))
        confirmation.confirm("A", listOf("A", "B"), 0)
        assertNull(confirmation.reasonToAsk(listOf("A", "B"), "A", 59))
        confirmation.confirm("A", listOf("A", "B"), 59)
        assertNull(confirmation.reasonToAsk(listOf("A", "B"), "A", 118))
        assertEquals(SendTargetConfirmation.Reason.Idle, confirmation.reasonToAsk(listOf("A", "B"), "A", 119))
    }

    @Test
    fun targetChangedOnItsOwnAsks() {
        val confirmation = SendTargetConfirmation(60)
        confirmation.confirm("A", listOf("A", "B", "C"), 0)
        assertEquals(SendTargetConfirmation.Reason.TargetChanged, confirmation.reasonToAsk(listOf("B", "C"), "B", 1))
    }

    @Test
    fun newlyConnectedReceiverAsks() {
        val confirmation = SendTargetConfirmation(60)
        confirmation.confirm("A", listOf("A"), 0)
        assertEquals(SendTargetConfirmation.Reason.NewReceiver, confirmation.reasonToAsk(listOf("A", "B"), "A", 1))
        confirmation.confirm("A", listOf("A", "B", "C"), 1)
        assertNull(confirmation.reasonToAsk(listOf("A", "C"), "A", 2))
    }

    @Test
    fun pickedTargetConnectingLaterDoesNotAsk() {
        val confirmation = SendTargetConfirmation(60)
        confirmation.confirm("B", listOf("A"), 0)
        assertNull(confirmation.reasonToAsk(listOf("A", "B"), "B", 1))
    }

    @Test
    fun singleReceiverStandingInForTheConfirmedOneAsks() {
        val confirmation = SendTargetConfirmation(60)
        confirmation.confirm("A", listOf("A", "B"), 0)
        assertEquals(SendTargetConfirmation.Reason.TargetChanged, confirmation.reasonToAsk(listOf("B"), "B", 1))
        assertNull(confirmation.reasonToAsk(listOf("A"), "A", 120))
    }
}

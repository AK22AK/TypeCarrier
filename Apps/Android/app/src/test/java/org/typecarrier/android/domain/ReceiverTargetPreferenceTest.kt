package org.typecarrier.android.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ReceiverTargetPreferenceTest {
    @Test
    fun mostRecentlyUsedWinsAndNeverUsedFallsBackToFirst() {
        val lastUsed = mapOf("a" to 200L, "z" to 100L)
        assertEquals("a", ReceiverTargetPreference.mostRecentlyUsed(listOf("z", "a"), lastUsed) { it })
        assertEquals("b", ReceiverTargetPreference.mostRecentlyUsed(listOf("b", "c"), lastUsed) { it })
        assertNull(ReceiverTargetPreference.mostRecentlyUsed(emptyList<String>(), lastUsed) { it })
    }

    @Test
    fun recordedKeepsOnlyTheMostRecentEntries() {
        var lastUsed = emptyMap<String, Long>()
        repeat(ReceiverTargetPreference.MAX_ENTRIES + 3) { index ->
            lastUsed = ReceiverTargetPreference.recorded(lastUsed, "mac-$index", index.toLong())
        }
        assertEquals(ReceiverTargetPreference.MAX_ENTRIES, lastUsed.size)
        assertNull(lastUsed["mac-0"])
        assertEquals(34L, lastUsed["mac-34"])
    }
}

class SendTargetConfirmationTest {
    @Test
    fun singleReceiverNeverAsks() {
        assertEquals(false, SendTargetConfirmation(60).needsConfirmation(listOf("A"), "A", 0))
    }

    @Test
    fun firstSendWithSeveralReceiversAsksThenNotAgainUntilIdle() {
        val confirmation = SendTargetConfirmation(60)
        assertEquals(true, confirmation.needsConfirmation(listOf("A", "B"), "A", 0))
        confirmation.confirm("A", listOf("A", "B"), 0)
        assertEquals(false, confirmation.needsConfirmation(listOf("A", "B"), "A", 59))
        confirmation.confirm("A", listOf("A", "B"), 59)
        assertEquals(false, confirmation.needsConfirmation(listOf("A", "B"), "A", 118))
        assertEquals(true, confirmation.needsConfirmation(listOf("A", "B"), "A", 119))
    }

    @Test
    fun targetChangedOnItsOwnAsks() {
        val confirmation = SendTargetConfirmation(60)
        confirmation.confirm("A", listOf("A", "B", "C"), 0)
        assertEquals(true, confirmation.needsConfirmation(listOf("B", "C"), "B", 1))
    }

    @Test
    fun newlyConnectedReceiverAsks() {
        val confirmation = SendTargetConfirmation(60)
        confirmation.confirm("A", listOf("A"), 0)
        assertEquals(true, confirmation.needsConfirmation(listOf("A", "B"), "A", 1))
        confirmation.confirm("A", listOf("A", "B", "C"), 1)
        assertEquals(false, confirmation.needsConfirmation(listOf("A", "C"), "A", 2))
    }

    @Test
    fun pickedTargetConnectingLaterDoesNotAsk() {
        val confirmation = SendTargetConfirmation(60)
        confirmation.confirm("B", listOf("A"), 0)
        assertEquals(false, confirmation.needsConfirmation(listOf("A", "B"), "B", 1))
    }
}

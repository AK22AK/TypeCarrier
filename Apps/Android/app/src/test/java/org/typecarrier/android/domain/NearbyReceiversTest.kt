package org.typecarrier.android.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

/** The same cases as `NearbyReceiverPreferencesTests` on iOS. */
class NearbyReceiversTest {
    private val ids = listOf("a", "b")
    private fun NearbyReceivers.visibleIDs() = visible(ids) { it }
    private fun NearbyReceivers.newIDs() = new(ids) { it }

    @Test
    fun acknowledgedReceiverStaysVisibleButIsNoLongerNew() {
        val receivers = NearbyReceivers().acknowledging(listOf("a"))
        assertEquals(ids, receivers.visibleIDs())
        assertEquals(listOf("b"), receivers.newIDs())
        assertSame(receivers, receivers.acknowledging(listOf("a")))
    }

    @Test
    fun hiddenReceiverDisappearsUntilShownAgainAndIsThenNotNew() {
        val hidden = NearbyReceivers().hiding("a", "客厅的 iMac")
        assertEquals(listOf("b"), hidden.visibleIDs())
        assertEquals(mapOf("a" to "客厅的 iMac"), hidden.hidden)

        val shown = hidden.unhiding("a")
        assertEquals(ids, shown.visibleIDs())
        assertEquals(listOf("b"), shown.newIDs())
    }

    @Test
    fun pairedReceiverIsNeitherNewNorHidden() {
        val receivers = NearbyReceivers().hiding("a", "A").paired(listOf("a", "b"))
        assertTrue(receivers.hidden.isEmpty())
        assertEquals(ids, receivers.visibleIDs())
        assertTrue(receivers.newIDs().isEmpty())
    }

    @Test
    fun onlyTheMostRecentAcknowledgementsAreKept() {
        val receivers = (0..NearbyReceivers.MAX_ACKNOWLEDGED).fold(NearbyReceivers()) { result, index ->
            result.acknowledging(listOf("id-$index"))
        }
        assertEquals(NearbyReceivers.MAX_ACKNOWLEDGED, receivers.acknowledged.size)
        assertEquals("id-1", receivers.acknowledged.first())
    }
}

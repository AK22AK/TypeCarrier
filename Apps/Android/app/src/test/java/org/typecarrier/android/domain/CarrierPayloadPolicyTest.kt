package org.typecarrier.android.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CarrierPayloadPolicyTest {
    @Test
    fun blankTextCannotSend() {
        assertFalse(CarrierPayloadPolicy.canSend(""))
        assertFalse(CarrierPayloadPolicy.canSend("   \n\t  "))
    }

    @Test
    fun visibleTextCanSend() {
        assertTrue(CarrierPayloadPolicy.canSend("hello"))
        assertTrue(CarrierPayloadPolicy.canSend("中文"))
        assertTrue(CarrierPayloadPolicy.canSend("first line\nsecond line"))
        assertTrue(CarrierPayloadPolicy.canSend("🙂"))
    }

    @Test
    fun lengthLimitMatchesIOS() {
        assertTrue(CarrierPayloadPolicy.canSend("a".repeat(9_999)))
        assertFalse(CarrierPayloadPolicy.canSend("a".repeat(10_000)))
        // 3,000 family emoji (18 bytes each) are within the character limit but over the byte limit.
        assertFalse(CarrierPayloadPolicy.canSend("👨‍👩‍👧".repeat(3_000)))
        assertTrue(CarrierPayloadPolicy.canSend("🙂".repeat(9_999)))
        // A family emoji counts as one character, like Swift's String.count.
        assertEquals(1, CarrierPayloadPolicy.characterCount("👨‍👩‍👧"))
    }

    @Test
    fun lengthIndicatorShowsOnlyNearTheLimit() {
        assertNull(CarrierTextLengthIndicator.of("a".repeat(8_999)))
        assertEquals(CarrierTextLengthIndicator(9_000, isOverLimit = false), CarrierTextLengthIndicator.of("a".repeat(9_000)))
        assertEquals("10000/9999", CarrierTextLengthIndicator.of("a".repeat(10_000))?.displayText)
        assertEquals(true, CarrierTextLengthIndicator.of("a".repeat(10_000))?.isOverLimit)
    }
}

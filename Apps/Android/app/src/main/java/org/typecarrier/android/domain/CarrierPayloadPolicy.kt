package org.typecarrier.android.domain

import java.text.BreakIterator

/** Mirrors `CarrierPayload` in Sources/TypeCarrierCore/CarrierPayload.swift: same limits, same counting. */
object CarrierPayloadPolicy {
    /** The most characters one send may carry. TypeCarrier relays dictated and typed text, not documents. */
    const val MAXIMUM_CHARACTER_COUNT = 9_999

    /** The character count appears only from here on, so it stays out of the way in normal use. */
    const val CHARACTER_COUNT_HINT_THRESHOLD = 9_000

    /** Keeps one send inside a single encrypted v2 frame with room for the envelope. */
    const val MAXIMUM_UTF8_BYTE_COUNT = 48_000

    fun hasContent(text: String): Boolean = text.trim().isNotEmpty()

    fun isWithinLengthLimit(text: String): Boolean =
        // Up to the character limit in UTF-16 units is always within both limits (≤ 3 bytes a unit).
        text.length <= MAXIMUM_CHARACTER_COUNT ||
            (utf8ByteCount(text) <= MAXIMUM_UTF8_BYTE_COUNT && characterCount(text) <= MAXIMUM_CHARACTER_COUNT)

    fun canSend(text: String): Boolean = hasContent(text) && isWithinLengthLimit(text)

    /** User-perceived characters (grapheme clusters), like Swift's `String.count`. */
    fun characterCount(text: String): Int {
        val iterator = BreakIterator.getCharacterInstance()
        iterator.setText(text)
        var count = 0
        while (iterator.next() != BreakIterator.DONE) count++
        return count
    }

    fun utf8ByteCount(text: String): Int {
        var bytes = 0
        var index = 0
        while (index < text.length) {
            val codePoint = text.codePointAt(index)
            bytes += when {
                codePoint < 0x80 -> 1
                codePoint < 0x800 -> 2
                codePoint < 0x10000 -> 3
                else -> 4
            }
            index += Character.charCount(codePoint)
        }
        return bytes
    }
}

/** What the editor shows about the text's length; mirrors `CarrierTextLengthIndicator`. */
data class CarrierTextLengthIndicator(val count: Int, val isOverLimit: Boolean) {
    val displayText: String get() = "$count/${CarrierPayloadPolicy.MAXIMUM_CHARACTER_COUNT}"

    companion object {
        /** Null while the text is well under the limit. */
        fun of(text: String): CarrierTextLengthIndicator? {
            // Cheap check first: fewer UTF-16 units than the threshold means fewer characters and
            // fewer UTF-8 bytes than it too.
            if (text.length < CarrierPayloadPolicy.CHARACTER_COUNT_HINT_THRESHOLD / 3) return null
            if (CarrierPayloadPolicy.utf8ByteCount(text) < CarrierPayloadPolicy.CHARACTER_COUNT_HINT_THRESHOLD) return null
            val count = CarrierPayloadPolicy.characterCount(text)
            return when {
                !CarrierPayloadPolicy.isWithinLengthLimit(text) -> CarrierTextLengthIndicator(count, isOverLimit = true)
                count >= CarrierPayloadPolicy.CHARACTER_COUNT_HINT_THRESHOLD -> CarrierTextLengthIndicator(count, isOverLimit = false)
                else -> null
            }
        }
    }
}

package org.typecarrier.android.domain

import java.text.BreakIterator
import java.text.Normalizer
import java.util.Locale

/**
 * The history search rule, the same on every platform (docs/ui-guidelines.md, 历史页布局).
 * iOS and macOS have the same rule in `RecordSearch.swift`; keep the two and their tests in step.
 *
 * Splits on whitespace; a record matches when its text contains every term, in any order.
 */
class RecordSearch(query: String) {
    private val terms = normalized(query).split(whitespace).filter { it.isNotEmpty() }

    /** False for an empty or blank query, which matches everything. */
    val isActive: Boolean get() = terms.isNotEmpty()

    fun matches(text: String): Boolean {
        if (!isActive) return true
        val normalized = normalized(text)
        return terms.all { it in normalized }
    }

    /** Keeps the order of the records. */
    fun filter(records: List<AndroidCarrierRecord>): List<AndroidCarrierRecord> =
        if (isActive) records.filter { matches(it.text) } else records

    /** A piece of a list row's text; matched pieces are highlighted. */
    data class Segment(val text: String, val isMatch: Boolean)

    /**
     * The row text split at the matches. It starts at the beginning when the first match should
     * fit in the row's two lines, otherwise "…" and a few characters before that match.
     */
    fun excerpt(text: String): List<Segment> {
        if (!isActive) return listOf(Segment(text, false))
        val characters = characters(text)
        // Normalized text with the character each unit came from, to map matches back.
        val units = StringBuilder()
        val owners = ArrayList<Int>(text.length)
        characters.forEachIndexed { index, character ->
            val normalized = normalized(character)
            units.append(normalized)
            repeat(normalized.length) { owners.add(index) }
        }
        val isMatch = BooleanArray(characters.size)
        var first: IntRange? = null
        for (term in terms) {
            var start = units.indexOf(term)
            while (start >= 0) {
                val match = owners[start]..owners[start + term.length - 1]
                for (index in match) isMatch[index] = true
                if (first == null || match.first < first.first) first = match
                start = units.indexOf(term, start + term.length)
            }
        }
        if (first == null) return listOf(Segment(text, false))

        var start = 0
        if (!fitsInTwoLines(characters.subList(0, first.last + 1))) {
            start = first.first
            while (start > 0 && first.first - start < LEADING_CONTEXT && !isNewline(characters[start - 1])) start--
            // Not from the middle of an English word, nor on the space after it.
            while (start > 0 && start < first.first && isWordPart(characters[start - 1]) && isWordPart(characters[start])) start++
            while (start < first.first && characters[start].isBlank()) start++
        }
        val end = minOf(characters.size, maxOf(first.last + 1, start + MAXIMUM_LENGTH))
        val segments = mutableListOf<Segment>()
        if (start > 0) segments += Segment("…", false)
        var index = start
        while (index < end) {
            val next = (index until end).firstOrNull { isMatch[it] != isMatch[index] } ?: end
            segments += Segment(characters.subList(index, next).joinToString(""), isMatch[index])
            index = next
        }
        return segments
    }

    private companion object {
        const val LEADING_CONTEXT = 8

        /** More than two lines can show. */
        const val MAXIMUM_LENGTH = 200

        /** An estimate in half-width columns, a little under what a phone row fits. */
        const val COLUMNS_PER_LINE = 30

        /** User-perceived characters, so a highlight never splits an emoji. */
        fun characters(text: String): List<String> {
            val iterator = BreakIterator.getCharacterInstance(Locale.ROOT).apply { setText(text) }
            val result = ArrayList<String>(text.length)
            var start = iterator.first()
            var end = iterator.next()
            while (end != BreakIterator.DONE) {
                result += text.substring(start, end)
                start = end
                end = iterator.next()
            }
            return result
        }

        fun isNewline(character: String): Boolean = character[0] in "\n\r\u000B\u000C\u0085\u2028\u2029"

        fun isWordPart(character: String): Boolean = character.all { it.code < 128 && it.isLetterOrDigit() }

        fun fitsInTwoLines(characters: List<String>): Boolean {
            var line = 0
            var column = 0
            for (character in characters) {
                if (isNewline(character)) {
                    line++
                    column = 0
                } else {
                    val width = if (character.all { it.code < 128 }) 1 else 2
                    if (column + width > COLUMNS_PER_LINE) {
                        line++
                        column = 0
                    }
                    column += width
                }
                if (line > 1) return false
            }
            return true
        }

        val whitespace = Regex("\\s+")

        /** Case and full/half width do not matter: "ＡＢＣ" and "abc" are the same. */
        fun normalized(text: String): String =
            Normalizer.normalize(text, Normalizer.Form.NFKC).lowercase(Locale.ROOT)
    }
}

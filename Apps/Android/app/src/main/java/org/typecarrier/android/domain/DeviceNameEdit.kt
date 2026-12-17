package org.typecarrier.android.domain

/** The save rule for this device's name, the same as DeviceNameEditState in TypeCarrierCore. */
object DeviceNameEdit {
    /**
     * What to store for [draft]: the custom name, "" for the system name, or null when nothing
     * changes. A blank draft, the untouched system name, or the system name put in with
     * "使用系统名称" ([systemSelected]) means the system name.
     */
    fun nameToSave(draft: String, customName: String, systemName: String, systemSelected: Boolean = false): String? {
        val name = DeviceNameLimit.limited(draft)
        val isSystem = name.isEmpty() || (name == DeviceNameLimit.limited(systemName) && (customName.isEmpty() || systemSelected))
        val next = if (isSystem) "" else name
        return next.takeIf { it != customName }
    }
}

/**
 * A device name is at most 63 UTF-8 bytes: the limit DNS-SD (Bonjour) puts on a service instance
 * name. The same rule as CarrierDeviceIdentity in TypeCarrierCore.
 */
object DeviceNameLimit {
    const val MAX_BYTES = 63

    /** Marks what was left out of a long name, as in TypeCarrierCore; the space keeps it apart from the text. */
    const val NAME_ELLIPSIS = "… "

    /** The trimmed name cut to whole characters within [MAX_BYTES]. */
    fun limited(name: String): String = clipped(name.trim()).trim()

    /** Whether a name, as the system gives it, is longer than a device name may be. */
    fun exceeds(name: String): Boolean = byteCount(name.trim()) > MAX_BYTES

    /** Cuts text to whole characters within [MAX_BYTES], without trimming: for a field being typed in. */
    fun clipped(text: String): String {
        if (byteCount(text) <= MAX_BYTES) return text
        val result = StringBuilder()
        var bytes = 0
        for (character in characters(text)) {
            val size = byteCount(character)
            if (bytes + size > MAX_BYTES) break
            result.append(character)
            bytes += size
        }
        return result.toString()
    }

    /**
     * Fits a name into two lines that keep both its start and its end: the text as it is when it
     * wraps into two lines, otherwise as much of the start as fits on line one and [NAME_ELLIPSIS] plus as much
     * of the end as fits on line two. [fitsTwoLines] and [fitsOneLine] measure with the real font.
     */
    fun twoLineHeadAndTail(text: String, fitsTwoLines: (String) -> Boolean, fitsOneLine: (String) -> Boolean): String {
        if (fitsTwoLines(text)) return text
        val chars = characters(text)
        var headCount = longestFitting(chars.size) { fitsOneLine(chars.take(it).joinToString("")) }
        // End the start part at a whole word too, when the cut falls inside one.
        if (headCount in 1 until chars.size && !chars[headCount - 1].isBlank() && !chars[headCount].isBlank()) {
            val space = (0 until headCount).lastOrNull { chars[it].isBlank() }
            if (space != null) headCount = space
        }
        var tailCount = longestFitting(chars.size - headCount) { fitsOneLine(NAME_ELLIPSIS + chars.takeLast(it).joinToString("")) }
        // Start the end part at a whole word when the cut falls inside one and a later space allows it.
        val tailStart = chars.size - tailCount
        if (tailStart > 0 && tailStart < chars.size && !chars[tailStart - 1].isBlank() && !chars[tailStart].isBlank()) {
            val space = (tailStart until chars.size).firstOrNull { chars[it].isBlank() }
            if (space != null) tailCount = chars.size - space - 1
        }
        val head = chars.take(headCount).joinToString("").trim()
        val tail = chars.takeLast(tailCount).joinToString("").trim()
        return "$head\n$NAME_ELLIPSIS$tail"
    }

    private fun longestFitting(limit: Int, fits: (Int) -> Boolean): Int {
        var low = 0
        var high = limit
        while (low < high) {
            val middle = (low + high + 1) / 2
            if (fits(middle)) low = middle else high = middle - 1
        }
        return low
    }

    private fun byteCount(text: String): Int = text.toByteArray(Charsets.UTF_8).size

    /** User-perceived characters, so an emoji or a combined letter is never split. */
    private fun characters(text: String): List<String> {
        val iterator = java.text.BreakIterator.getCharacterInstance()
        iterator.setText(text)
        val result = mutableListOf<String>()
        var start = iterator.first()
        var end = iterator.next()
        while (end != java.text.BreakIterator.DONE) {
            result.add(text.substring(start, end))
            start = end
            end = iterator.next()
        }
        return result
    }
}

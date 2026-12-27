package org.typecarrier.android.domain

/**
 * What the person decided about computers seen nearby that this phone has not paired with, by
 * stable receiver ID. Same rule as iOS `NearbyReceiverPreferences`.
 *
 * - Acknowledged: no longer announced as new, but still listed and offered for pairing.
 * - Hidden: not listed, offered or announced anywhere until the person shows it again. Maps to the
 *   name when it was hidden, to list it while it is away.
 */
data class NearbyReceivers(
    /** Oldest first; only the most recent [MAX_ACKNOWLEDGED] are kept. */
    val acknowledged: List<String> = emptyList(),
    val hidden: Map<String, String> = emptyMap(),
) {
    fun <T> visible(receivers: List<T>, id: (T) -> String): List<T> = receivers.filter { id(it) !in hidden }

    /** Visible receivers the person has not been told about yet. */
    fun <T> new(receivers: List<T>, id: (T) -> String): List<T> =
        visible(receivers, id).filter { id(it) !in acknowledged }

    fun acknowledging(ids: Collection<String>): NearbyReceivers {
        val added = ids.distinct() - acknowledged.toSet()
        return if (added.isEmpty()) this else copy(acknowledged = (acknowledged + added).takeLast(MAX_ACKNOWLEDGED))
    }

    fun hiding(id: String, name: String): NearbyReceivers =
        copy(hidden = hidden + (id to name)).acknowledging(listOf(id))

    /** Shows a hidden receiver again. It stays acknowledged: the person just dealt with it. */
    fun unhiding(id: String): NearbyReceivers = if (id in hidden) copy(hidden = hidden - id) else this

    /** A paired receiver is neither new nor hidden, also after its pairing is removed. */
    fun paired(ids: Collection<String>): NearbyReceivers =
        ids.fold(acknowledging(ids)) { result, id -> result.unhiding(id) }

    companion object {
        const val MAX_ACKNOWLEDGED = 128
    }
}

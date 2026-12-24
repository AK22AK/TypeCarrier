package org.typecarrier.android.domain

import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter

// Same rules as Apple's RecordTimeline.swift (docs/ui-guidelines.md, 历史页布局).

/**
 * The time a list sorts, groups and shows this record by: when a draft was last changed, and when
 * anything else was sent or received, so editing it later does not move it.
 */
val AndroidCarrierRecord.listDate: Instant
    get() = Instant.parse(if (kind == AndroidRecordKind.Draft) updatedAt else createdAt)

/** List order, by [listDate]. */
val newestRecordFirst: Comparator<AndroidCarrierRecord> =
    compareByDescending<AndroidCarrierRecord> { it.listDate }.thenByDescending { Instant.parse(it.createdAt) }

/** The records of one stretch of time, under one header in a history list. */
data class RecordTimeGroup(val title: String, val records: List<AndroidCarrierRecord>) {
    companion object {
        /** Newest group first, without empty ones. Keeps the order of the records. */
        fun group(records: List<AndroidCarrierRecord>, now: ZonedDateTime = ZonedDateTime.now()): List<RecordTimeGroup> {
            val today = now.toLocalDate()
            val starts = listOf("今天" to 0L, "昨天" to 1L, "过去 7 天" to 7L, "过去 30 天" to 30L)
                .map { (title, days) -> title to today.minusDays(days) }
            val oldest = "更早"
            val byTitle = records.groupBy { record ->
                val day = record.listDate.atZone(now.zone).toLocalDate()
                starts.firstOrNull { (_, start) -> day >= start }?.first ?: oldest
            }
            return (starts.map { it.first } + oldest).mapNotNull { title -> byTitle[title]?.let { RecordTimeGroup(title, it) } }
        }
    }
}

/** How lists write a record's time. The year appears only when it is not this one. */
object RecordTimeText {
    private val clock = DateTimeFormatter.ofPattern("HH:mm")

    /** Under a [RecordTimeGroup] header, which already names today and yesterday. */
    fun grouped(date: Instant, now: ZonedDateTime = ZonedDateTime.now()): String {
        val local = date.atZone(now.zone)
        return if (local.toLocalDate() >= now.toLocalDate().minusDays(1)) local.toLocalTime().format(clock) else full(date, now)
    }

    /** Where nothing else names the day. */
    fun full(date: Instant, now: ZonedDateTime = ZonedDateTime.now()): String {
        val local = date.atZone(now.zone)
        val time: LocalTime = local.toLocalTime()
        return "${day(local.toLocalDate(), now.toLocalDate())} ${time.format(clock)}"
    }

    private fun day(date: LocalDate, today: LocalDate): String = when (date) {
        today -> "今天"
        today.minusDays(1) -> "昨天"
        else -> (if (date.year == today.year) "" else "${date.year}年") + "${date.monthValue}月${date.dayOfMonth}日"
    }
}

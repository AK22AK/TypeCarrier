package org.typecarrier.android.domain

import java.time.ZoneId
import java.time.ZonedDateTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Same cases as Apple's RecordTimelineTests. */
class RecordTimelineTest {
    @Test
    fun groupsStartAtMidnightAndKeepOrder() {
        val records = listOf(
            date(2026, 12, 24, 13, 28), date(2026, 12, 24, 0, 0),
            date(2026, 12, 23, 23, 59), date(2026, 12, 23, 0, 0),
            date(2026, 12, 22, 23, 59), date(2026, 12, 17, 0, 0),
            date(2026, 12, 16, 23, 59), date(2026, 11, 24, 0, 0),
            date(2026, 11, 23, 23, 59), date(2024, 1, 1, 8, 0),
        ).map { record(AndroidRecordKind.Outgoing, it) }
        val groups = RecordTimeGroup.group(records, now = date(2026, 12, 24, 13, 28))
        assertEquals(listOf("今天", "昨天", "过去 7 天", "过去 30 天", "更早"), groups.map { it.title })
        assertEquals(listOf(2, 2, 2, 2, 2), groups.map { it.records.size })
        assertEquals(records, groups.flatMap { it.records })
    }

    @Test
    fun emptyGroupsAreLeftOut() {
        val now = date(2026, 12, 24, 13, 28)
        assertTrue(RecordTimeGroup.group(emptyList(), now).isEmpty())
        val groups = RecordTimeGroup.group(listOf(record(AndroidRecordKind.Outgoing, date(2026, 12, 1, 9, 0))), now)
        assertEquals(listOf("过去 30 天"), groups.map { it.title })
    }

    /** Editing a draft moves it to the top; editing a sent or received record does not. */
    @Test
    fun onlyDraftsAreListedByTheirLastChange() {
        val now = date(2026, 12, 24, 13, 28)
        val old = date(2026, 12, 1, 9, 0)
        val draft = record(AndroidRecordKind.Draft, old, updated = now)
        val sent = record(AndroidRecordKind.Outgoing, old, updated = now)
        val received = record(AndroidRecordKind.Incoming, old, updated = now)
        val recent = record(AndroidRecordKind.Outgoing, date(2026, 12, 20, 9, 0))
        assertEquals(now.toInstant(), draft.listDate)
        assertEquals(old.toInstant(), sent.listDate)
        assertEquals(old.toInstant(), received.listDate)
        assertEquals(listOf(draft, recent, sent), listOf(sent, recent, draft).sortedWith(newestRecordFirst))
    }

    @Test
    fun timeText() {
        val now = date(2027, 1, 1, 13, 28)
        listOf(
            Triple(date(2027, 1, 1, 0, 5), "00:05", "今天 00:05"),
            Triple(date(2026, 12, 31, 23, 59), "23:59", "昨天 23:59"),
            Triple(date(2026, 12, 30, 9, 30), "2026年12月30日 09:30", "2026年12月30日 09:30"),
        ).forEach { (date, grouped, full) ->
            assertEquals(grouped, RecordTimeText.grouped(date.toInstant(), now))
            assertEquals(full, RecordTimeText.full(date.toInstant(), now))
        }
        assertEquals("3月5日 09:08", RecordTimeText.grouped(date(2026, 3, 5, 9, 8).toInstant(), date(2026, 12, 24, 13, 28)))
    }

    private fun date(year: Int, month: Int, day: Int, hour: Int, minute: Int): ZonedDateTime =
        ZonedDateTime.of(year, month, day, hour, minute, 0, 0, ZoneId.of("Asia/Shanghai"))

    private fun record(kind: AndroidRecordKind, created: ZonedDateTime, updated: ZonedDateTime = created) = AndroidCarrierRecord(
        id = "$kind-$created",
        kind = kind,
        status = if (kind == AndroidRecordKind.Draft) AndroidRecordStatus.Draft else AndroidRecordStatus.Sent,
        text = "text",
        createdAt = created.toInstant().toString(),
        updatedAt = updated.toInstant().toString(),
    )
}

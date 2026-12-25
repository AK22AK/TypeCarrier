package org.typecarrier.android.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Same cases as Apple's RecordSearchTests. */
class RecordSearchTest {
    @Test
    fun blankQueryMatchesEverything() {
        assertTrue(RecordSearch(" \n\u3000").matches("任意文字"))
    }

    @Test
    fun ignoresCase() {
        assertTrue(RecordSearch("hello").matches("Say HELLO"))
        assertTrue(RecordSearch("HELLO").matches("say hello"))
    }

    @Test
    fun ignoresFullAndHalfWidth() {
        assertTrue(RecordSearch("abc123").matches("ＡＢＣ１２３"))
        assertTrue(RecordSearch("ＡＢＣ").matches("abc"))
    }

    @Test
    fun trimsAndRequiresEveryTermInAnyOrder() {
        assertTrue(RecordSearch("  会议 ").matches("明天的会议"))
        assertTrue(RecordSearch("明天　会议").matches("会议改到明天"))
        assertFalse(RecordSearch("明天 会议").matches("会议取消"))
    }

    @Test
    fun findsTextPastTheFirstLines() {
        assertTrue(RecordSearch("末尾").matches("一\n二\n三\n四\n末尾"))
    }

    @Test
    fun treatsSymbolsLiterally() {
        assertFalse(RecordSearch("a.c").matches("abc"))
        assertTrue(RecordSearch("100%").matches("进度 100%"))
    }

    @Test
    fun matchesPartOfAnEmojiSequence() {
        assertTrue(RecordSearch("👨").matches("👨‍👩‍👧"))
    }

    @Test
    fun excerptHighlightsEveryMatch() {
        assertEquals("[会议]用 [ＴＹＰＥ]，[会议]室", marked("会议 type", "会议用 ＴＹＰＥ，会议室"))
        assertEquals("x[ab]y", marked("a ab", "xaby"))
        assertEquals("没有匹配", marked("无", "没有匹配"))
        assertEquals("全文", marked(" ", "全文"))
    }

    @Test
    fun excerptKeepsTheStartWhenTheMatchIsInTwoLines() {
        assertEquals("第一行\n这里提到[会议]\n第三行", marked("会议", "第一行\n这里提到会议\n第三行"))
    }

    @Test
    fun excerptStartsNearAMatchFurtherDown() {
        assertEquals("…这里才提到[会议]\n后面", marked("会议", "第一行\n第二行\n这里才提到会议\n后面"))
        assertEquals("…八九十一二三四五[末尾]了", marked("末尾", "一二三四五六七八九十一二三四五六七八九十一二三四五六七八九十一二三四五末尾了"))
    }

    @Test
    fun excerptStartsAtAWholeWord() {
        assertEquals("…the [Type]Carrier app", marked("type", "a\nb\nopen the TypeCarrier app"))
    }

    @Test
    fun excerptKeepsEmojiWhole() {
        assertEquals("看[👨‍👩‍👧]", marked("👨", "看👨‍👩‍👧"))
    }

    /** The excerpt with the matched pieces in brackets. */
    private fun marked(query: String, text: String): String =
        RecordSearch(query).excerpt(text).joinToString("") { if (it.isMatch) "[${it.text}]" else it.text }

    @Test
    fun filterKeepsOrderAndSearchesTextOnly() {
        val records = listOf("b 会议", "其他", "a 会议").mapIndexed { index, text ->
            AndroidCarrierRecord(
                id = index.toString(),
                kind = AndroidRecordKind.Outgoing,
                status = AndroidRecordStatus.Received,
                text = text,
                createdAt = "",
                updatedAt = "",
                detail = "其他 会议",
                sourceDeviceName = "会议",
            )
        }
        assertEquals(listOf("b 会议", "a 会议"), RecordSearch("会议").filter(records).map { it.text })
        assertEquals(records, RecordSearch(" ").filter(records))
        assertFalse(RecordSearch(" ").isActive)
    }
}

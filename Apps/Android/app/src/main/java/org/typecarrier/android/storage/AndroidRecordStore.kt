package org.typecarrier.android.storage

import java.io.File
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import org.typecarrier.android.domain.AndroidCarrierRecord
import org.typecarrier.android.domain.AndroidRecordKind
import org.typecarrier.android.domain.newestRecordFirst

class AndroidRecordStore(
    private val file: File,
    private val limit: Int = 200,
) {
    private val json = Json {
        encodeDefaults = true
        explicitNulls = false
        ignoreUnknownKeys = true
        prettyPrint = true
    }

    var records: List<AndroidCarrierRecord> = loadRecords()
        private set

    val drafts: List<AndroidCarrierRecord>
        get() = records.filter { it.kind == AndroidRecordKind.Draft }

    val outgoingHistory: List<AndroidCarrierRecord>
        get() = records.filter { it.kind == AndroidRecordKind.Outgoing }

    fun upsert(record: AndroidCarrierRecord) {
        records = trimmed(records.filterNot { it.id == record.id } + record)
        save()
    }

    /**
     * Takes one draft out and puts another in with a single write, so a swap also works when the
     * drafts are full. Returns false, changing nothing, when there would be too many drafts.
     */
    fun exchangeDraft(removing: String?, adding: AndroidCarrierRecord?, maximumDrafts: Int): Boolean {
        val next = trimmed(records.filterNot { it.id == removing || it.id == adding?.id } + listOfNotNull(adding))
        val count = next.count { it.kind == AndroidRecordKind.Draft }
        if (adding != null && count > maxOf(maximumDrafts, drafts.size)) return false
        save(next)
        records = next
        return true
    }

    fun delete(id: String) {
        records = records.filterNot { it.id == id }
        save()
    }

    fun deleteAll(kind: AndroidRecordKind) {
        records = records.filterNot { it.kind == kind }
        save()
    }

    private fun loadRecords(): List<AndroidCarrierRecord> {
        if (!file.exists()) {
            return emptyList()
        }

        return runCatching {
            json.decodeFromString(ListSerializer(AndroidCarrierRecord.serializer()), file.readText())
                .let(::trimmed)
        }.getOrElse {
            emptyList()
        }
    }

    /** Newest first. Old history makes room when there are too many records, never a draft. */
    private fun trimmed(all: List<AndroidCarrierRecord>): List<AndroidCarrierRecord> {
        var room = limit - all.count { it.kind == AndroidRecordKind.Draft }
        return all.sortedWith(newestRecordFirst).filter { it.kind == AndroidRecordKind.Draft || room-- > 0 }
    }

    private fun save(all: List<AndroidCarrierRecord> = records) {
        file.parentFile?.mkdirs()
        file.writeText(json.encodeToString(ListSerializer(AndroidCarrierRecord.serializer()), all))
    }
}

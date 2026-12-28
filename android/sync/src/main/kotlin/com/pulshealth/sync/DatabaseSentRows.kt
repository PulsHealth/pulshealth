package com.pulshealth.sync

import android.database.sqlite.SQLiteOpenHelper
import com.pulshealth.core.sharing.SentRows
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Which records went to one request, and in how many rows. Never a reading. */
internal class DatabaseSentRows(private val database: SQLiteOpenHelper, private val server: Long) : SentRows {
    override suspend fun get(ids: Collection<String>) = withContext(Dispatchers.IO) {
        ids.distinct().chunked(500).flatMap { some ->
            database.readableDatabase.all(
                "SELECT record_id, type, start, modified, rows FROM sent_rows WHERE server = ? AND record_id IN (${some.joinToString { "?" }})",
                server, *some.toTypedArray(),
            ) { SentRows.Entry(getString(0), getString(1), getLong(2), if (isNull(3)) null else getLong(3), getInt(4)) }
        }.associateBy { it.id }
    }

    override suspend fun put(entries: List<SentRows.Entry>) = withContext(Dispatchers.IO) {
        database.writableDatabase.transaction {
            for (it in entries) {
                // Adds nothing when the request was removed meanwhile.
                execSQL(
                    "INSERT OR REPLACE INTO sent_rows SELECT id, ?, ?, ?, ?, ? FROM server WHERE id = ?",
                    arrayOf<Any?>(it.id, it.type, it.start, it.modified, it.rows, server),
                )
            }
        }
    }

    override suspend fun remove(ids: Collection<String>) = withContext(Dispatchers.IO) {
        database.writableDatabase.transaction {
            for (it in ids) execSQL("DELETE FROM sent_rows WHERE server = ? AND record_id = ?", arrayOf<Any>(server, it))
        }
    }

    override suspend fun ids(type: String, from: Long, until: Long): Set<String> = withContext(Dispatchers.IO) {
        database.readableDatabase.all(
            "SELECT record_id FROM sent_rows WHERE server = ? AND type = ? AND start >= ? AND start < ?", server, type, from, until,
        ) { getString(0) }.toHashSet()
    }
}

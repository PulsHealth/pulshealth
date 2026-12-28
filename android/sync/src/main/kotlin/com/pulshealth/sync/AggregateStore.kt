package com.pulshealth.sync

import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import com.pulshealth.core.AggregateProgress
import com.pulshealth.core.AggregateStore
import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateSeries
import com.pulshealth.core.export.AggregateUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** What the database calls a series: `StepsRecord.count.sum.day`. */
val AggregateSeries.key get() = "$type.$field.${function.wire}.${unit.wire}"

fun aggregateSeries(key: String): AggregateSeries? {
    val parts = key.split('.')
    if (parts.size != 4) return null
    return AggregateSeries(
        parts[0], parts[1],
        AggregateFunction.entries.find { it.wire == parts[2] } ?: return null,
        AggregateUnit.entries.find { it.wire == parts[3] } ?: return null,
    )
}

/** How far each series has come. Times only, never a value. */
internal class DatabaseAggregates(private val database: SQLiteOpenHelper, private val server: Long) : AggregateStore {
    override suspend fun progress(series: AggregateSeries) = withContext(Dispatchers.IO) {
        database.readableDatabase.first(
            """SELECT since, read_back_to, complete, had_history_access, through, checked_at, all_at
               FROM aggregate_progress WHERE server = ? AND series = ?""",
            server, series.key,
        ) {
            fun time(column: Int) = if (isNull(column)) null else getLong(column)
            AggregateProgress(time(0), time(1), getInt(2) == 1, getInt(3) == 1, time(4), time(5), time(6))
        } ?: AggregateProgress()
    }

    override suspend fun save(series: Collection<AggregateSeries>, progress: AggregateProgress) = withContext(Dispatchers.IO) {
        database.writableDatabase.transaction {
            for (one in series) {
                // Adds nothing when the server was removed meanwhile.
                execSQL(
                    "INSERT OR REPLACE INTO aggregate_progress SELECT id, ?, ?, ?, ?, ?, ?, ?, ? FROM server WHERE id = ?",
                    arrayOf<Any?>(
                        one.key, progress.from, progress.readBackTo, if (progress.complete) 1 else 0,
                        if (progress.hadHistoryAccess) 1 else 0, progress.through, progress.checkedAt, progress.allAt, server,
                    ),
                )
            }
        }
    }

    companion object {
        fun create(db: SQLiteDatabase) = db.execSQL(
            """CREATE TABLE aggregate_progress (
                server INTEGER NOT NULL REFERENCES server ON DELETE CASCADE, series TEXT NOT NULL,
                since INTEGER, read_back_to INTEGER, complete INTEGER NOT NULL, had_history_access INTEGER NOT NULL,
                through INTEGER, checked_at INTEGER, all_at INTEGER,
                PRIMARY KEY (server, series)) WITHOUT ROWID""",
        )
    }
}

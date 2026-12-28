package com.pulshealth.sync

import android.database.sqlite.SQLiteDatabase
import com.pulshealth.core.DayTotalsProgress
import com.pulshealth.core.DayTotalsStore
import java.time.LocalDate
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Which days one server still needs a total for. */
internal class DatabaseDayTotals(private val database: SyncDatabase, private val server: Long) : DayTotalsStore {
    override suspend fun progress(type: String) = withContext(Dispatchers.IO) {
        fun day(text: String?) = text?.let(LocalDate::parse)
        database.readableDatabase.first(
            """SELECT changed_from, oldest, through, deleted, just_deleted, all_at
               FROM day_totals WHERE server = ? AND type = ?""",
            server, type,
        ) {
            DayTotalsProgress(
                changedFrom = day(getString(0)),
                oldest = day(getString(1)),
                through = day(getString(2)),
                deleted = getInt(3) == 1,
                justDeleted = getInt(4) == 1,
                allAt = if (isNull(5)) null else getLong(5),
            )
        } ?: DayTotalsProgress()
    }

    override suspend fun save(type: String, progress: DayTotalsProgress) = withContext(Dispatchers.IO) {
        database.writableDatabase.execSQL(
            "INSERT OR REPLACE INTO day_totals VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
            arrayOf<Any?>(
                server, type, progress.changedFrom?.toString(), progress.oldest?.toString(), progress.through?.toString(),
                if (progress.deleted) 1 else 0, if (progress.justDeleted) 1 else 0, progress.allAt,
            ),
        )
    }

    companion object {
        fun create(db: SQLiteDatabase) = db.execSQL(
            """CREATE TABLE day_totals (
                server INTEGER NOT NULL REFERENCES server ON DELETE CASCADE, type TEXT NOT NULL,
                changed_from TEXT, oldest TEXT, through TEXT, deleted INTEGER NOT NULL,
                just_deleted INTEGER NOT NULL, all_at INTEGER,
                PRIMARY KEY (server, type)) WITHOUT ROWID""",
        )
    }
}

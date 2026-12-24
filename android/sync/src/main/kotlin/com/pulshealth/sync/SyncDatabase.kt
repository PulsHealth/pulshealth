package com.pulshealth.sync

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import com.pulshealth.core.PairingCode
import com.pulshealth.core.SyncStore
import com.pulshealth.core.TypeProgress
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** A server this phone sends to. Its token stays in the database, encrypted. */
data class Server(val id: Long, val url: String, val userID: String)

/** One run, for the person to see what happened while the app was closed. */
data class RunEntry(
    val time: Long,
    val reason: String,
    val sent: Int,
    val deleted: Int,
    val maps: Int,
    /** The name of a [SyncProblem], or null when all went well. */
    val problem: String?,
    /** What the server said, when it said something. */
    val detail: String?,
)

/**
 * Servers, progress and the list of runs. Never a health reading: only
 * bookmarks, dates, counts, and the IDs of workouts whose map is still to come.
 */
class SyncDatabase(context: Context) : SQLiteOpenHelper(context, "sync.db", null, 1) {
    override fun onConfigure(db: SQLiteDatabase) {
        db.setForeignKeyConstraintsEnabled(true)
        db.enableWriteAheadLogging()
    }

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE device (id TEXT NOT NULL)")
        db.execSQL("INSERT INTO device VALUES (?)", arrayOf(UUID.randomUUID().toString()))
        db.execSQL(
            """CREATE TABLE server (
                id INTEGER PRIMARY KEY AUTOINCREMENT, url TEXT NOT NULL, user_id TEXT NOT NULL,
                token BLOB NOT NULL, UNIQUE (url, user_id))""",
        )
        db.execSQL(
            """CREATE TABLE progress (
                server INTEGER NOT NULL REFERENCES server ON DELETE CASCADE, type TEXT NOT NULL,
                changes_token TEXT, read_back_to INTEGER, history_complete INTEGER NOT NULL,
                had_history_access INTEGER NOT NULL, records_sent INTEGER NOT NULL,
                PRIMARY KEY (server, type)) WITHOUT ROWID""",
        )
        db.execSQL(
            """CREATE TABLE waiting_route (
                server INTEGER NOT NULL REFERENCES server ON DELETE CASCADE, record_id TEXT NOT NULL,
                PRIMARY KEY (server, record_id))""",
        )
        db.execSQL(
            """CREATE TABLE run (
                id INTEGER PRIMARY KEY AUTOINCREMENT, server INTEGER NOT NULL REFERENCES server ON DELETE CASCADE,
                time INTEGER NOT NULL, reason TEXT NOT NULL, sent INTEGER NOT NULL, deleted INTEGER NOT NULL,
                maps INTEGER NOT NULL, problem TEXT, detail TEXT)""",
        )
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) = Unit

    /** Made at the first start, and never backed up, so a new phone has its own. */
    fun deviceID(): String = readableDatabase.first("SELECT id FROM device") { getString(0) }!!

    fun server(): Server? = readableDatabase.first("SELECT id, url, user_id FROM server ORDER BY id LIMIT 1") {
        Server(getLong(0), getString(1), getString(2))
    }

    fun token(server: Server): String? =
        readableDatabase.first("SELECT token FROM server WHERE id = ?", server.id) { getBlob(0) }?.let(TokenVault::open)

    /** The same address and person again is a new token for the server already there. */
    fun save(code: PairingCode) = writableDatabase.transaction {
        val token = TokenVault.seal(code.token)
        execSQL(
            """INSERT INTO server (url, user_id, token) VALUES (?, ?, ?)
               ON CONFLICT (url, user_id) DO UPDATE SET token = excluded.token""",
            arrayOf(code.serverURL, code.userID, token),
        )
    }

    fun remove(server: Server) {
        writableDatabase.delete("server", "id = ?", arrayOf("${server.id}"))
    }

    fun runs(server: Server, limit: Int = 30): List<RunEntry> = readableDatabase.all(
        "SELECT time, reason, sent, deleted, maps, problem, detail FROM run WHERE server = ? ORDER BY id DESC LIMIT $limit",
        server.id,
    ) { RunEntry(getLong(0), getString(1), getInt(2), getInt(3), getInt(4), getString(5), getString(6)) }

    fun add(server: Server, run: RunEntry) = writableDatabase.transaction {
        val values = ContentValues()
        values.put("server", server.id)
        values.put("time", run.time)
        values.put("reason", run.reason)
        values.put("sent", run.sent)
        values.put("deleted", run.deleted)
        values.put("maps", run.maps)
        values.put("problem", run.problem)
        values.put("detail", run.detail)
        // Throws nothing, and adds nothing, when the server was removed meanwhile.
        insert("run", null, values)
        execSQL(
            "DELETE FROM run WHERE server = ?1 AND id <= (SELECT max(id) FROM run WHERE server = ?1) - 500",
            arrayOf<Any>(server.id),
        )
    }

    fun store(server: Server): SyncStore = Store(server.id)

    private inner class Store(private val server: Long) : SyncStore {
        override suspend fun progress(type: String) = withContext(Dispatchers.IO) {
            readableDatabase.first(
                """SELECT changes_token, read_back_to, history_complete, had_history_access, records_sent
                   FROM progress WHERE server = ? AND type = ?""",
                server, type,
            ) {
                TypeProgress(
                    getString(0), if (isNull(1)) null else getLong(1), getInt(2) == 1, getInt(3) == 1, getLong(4),
                )
            } ?: TypeProgress()
        }

        override suspend fun commit(
            type: String,
            progress: TypeProgress,
            routesToSend: List<String>,
            routesSettled: List<String>,
        ) = withContext(Dispatchers.IO) {
            writableDatabase.transaction {
                execSQL(
                    "INSERT OR REPLACE INTO progress VALUES (?, ?, ?, ?, ?, ?, ?)",
                    arrayOf<Any?>(
                        server, type, progress.changesToken, progress.readBackTo,
                        if (progress.historyComplete) 1 else 0, if (progress.hadHistoryAccess) 1 else 0,
                        progress.recordsSent,
                    ),
                )
                routesSettled.forEach { settle(it) }
                routesToSend.forEach {
                    execSQL("INSERT OR IGNORE INTO waiting_route VALUES (?, ?)", arrayOf<Any>(server, it))
                }
            }
        }

        override suspend fun waitingRoutes() = withContext(Dispatchers.IO) {
            readableDatabase.all("SELECT record_id FROM waiting_route WHERE server = ? ORDER BY rowid", server) {
                getString(0)
            }
        }

        override suspend fun settleRoute(recordID: String) = withContext(Dispatchers.IO) {
            writableDatabase.settle(recordID)
        }

        private fun SQLiteDatabase.settle(recordID: String) =
            execSQL("DELETE FROM waiting_route WHERE server = ? AND record_id = ?", arrayOf<Any>(server, recordID))
    }
}

private fun <T> SQLiteDatabase.all(sql: String, vararg arguments: Any, read: Cursor.() -> T): List<T> =
    rawQuery(sql, Array(arguments.size) { "${arguments[it]}" }).use { cursor ->
        buildList { while (cursor.moveToNext()) add(cursor.read()) }
    }

private fun <T> SQLiteDatabase.first(sql: String, vararg arguments: Any, read: Cursor.() -> T): T? =
    all(sql, *arguments, read = read).firstOrNull()

private inline fun SQLiteDatabase.transaction(action: SQLiteDatabase.() -> Unit) {
    beginTransaction()
    try {
        action()
        setTransactionSuccessful()
    } finally {
        endTransaction()
    }
}

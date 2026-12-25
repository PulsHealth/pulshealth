package com.pulshealth.sync

import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import com.pulshealth.core.DayTotalsStore
import com.pulshealth.core.PairingCode
import com.pulshealth.core.RecordType
import com.pulshealth.core.SyncStore
import com.pulshealth.core.TypeProgress
import com.pulshealth.core.member.Application
import com.pulshealth.core.member.Membership
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json

/** A server this phone sends to. Its token stays in the database, encrypted. */
data class Server(
    val id: Long,
    val url: String,
    val userID: String,
    /** What the person calls it, or null for its address. */
    val name: String?,
    /** What it gets, whether or not Android allows reading all of it. */
    val types: Set<RecordType>,
    /** Whether workouts go with their map, where Android allows it. */
    val maps: Boolean,
    /** Nothing that started before this time is sent. Null: everything. */
    val from: Long?,
    /** Nothing is sent to it, whatever starts a sync. */
    val paused: Boolean,
)

/** What was sent once for a link, without a connection. */
data class SentCopy(
    val id: Long,
    val time: Long,
    /** The server's address, and as whom. */
    val url: String,
    val userID: String,
    val types: Set<RecordType>,
    /** Milliseconds, the end excluded. */
    val period: LongRange,
)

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
 * Servers, progress, the list of runs and of copies sent once. Never a health
 * reading: only bookmarks, dates, counts, and the IDs of workouts whose map the
 * server does not have.
 */
class SyncDatabase(context: Context) : SQLiteOpenHelper(context, "sync.db", null, 1) {
    private val offered by lazy { HealthConnectSource.offered(context) }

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
                token BLOB NOT NULL, name TEXT, types TEXT NOT NULL,
                maps INTEGER NOT NULL, since INTEGER, paused INTEGER NOT NULL DEFAULT 0,
                UNIQUE (url, user_id))""",
        )
        db.execSQL(
            """CREATE TABLE progress (
                server INTEGER NOT NULL REFERENCES server ON DELETE CASCADE, type TEXT NOT NULL,
                changes_token TEXT, read_back_to INTEGER, history_complete INTEGER NOT NULL, history_from INTEGER,
                had_history_access INTEGER NOT NULL, records_sent INTEGER NOT NULL,
                compare_before INTEGER,
                PRIMARY KEY (server, type)) WITHOUT ROWID""",
        )
        DatabaseDayTotals.create(db)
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
        db.execSQL(
            """CREATE TABLE copy (
                id INTEGER PRIMARY KEY AUTOINCREMENT, time INTEGER NOT NULL, url TEXT NOT NULL, user_id TEXT NOT NULL,
                types TEXT NOT NULL, first INTEGER NOT NULL, last INTEGER NOT NULL)""",
        )

        // A business is a server of its own, so that everything about progress is
        // the same. This is what makes it one, with the token for PulsHealth.
        db.execSQL(
            """CREATE TABLE member (
                server INTEGER PRIMARY KEY REFERENCES server ON DELETE CASCADE,
                state TEXT NOT NULL, token BLOB)""",
        )
        // One at most: what was sent to join, until it is answered.
        db.execSQL("CREATE TABLE application (state TEXT NOT NULL)")
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) = Unit

    /** Made at the first start, and never backed up, so a new phone has its own. */
    fun deviceID(): String = readableDatabase.first("SELECT id FROM device") { getString(0) }!!

    fun servers(): List<Server> =
        readableDatabase.all("SELECT id, url, user_id, name, types, maps, since, paused FROM server WHERE id NOT IN (SELECT server FROM member) ORDER BY id") {
            Server(
                getLong(0), getString(1), getString(2), getString(3), types(getString(4)),
                getInt(5) == 1, if (isNull(6)) null else getLong(6), getInt(7) == 1,
            )
        }

    fun token(server: Server): String? =
        readableDatabase.first("SELECT token FROM server WHERE id = ?", server.id) { getBlob(0) }?.let(TokenVault::open)

    /**
     * Adds a server and returns its ID. The same address and person again is the
     * server already there: it keeps its progress and its first day, gets the
     * new token, and goes on if it was paused.
     */
    fun save(code: PairingCode, types: Set<RecordType>, maps: Boolean, from: Long?): Long {
        val token = TokenVault.seal(code.token)
        writableDatabase.transaction {
            execSQL(
                """INSERT INTO server (url, user_id, token, types, maps, since) VALUES (?, ?, ?, ?, ?, ?)
                   ON CONFLICT (url, user_id) DO UPDATE SET
                       token = excluded.token, types = excluded.types, maps = excluded.maps, paused = 0""",
                arrayOf<Any?>(code.serverURL, code.userID, token, names(types), if (maps) 1 else 0, from),
            )
        }
        return readableDatabase.first(
            "SELECT id FROM server WHERE url = ? AND user_id = ?", code.serverURL, code.userID,
        ) { getLong(0) }!!
    }

    /** What the person can change on a server; its address and user stay. */
    fun update(server: Server) {
        val values = ContentValues()
        values.put("name", server.name)
        values.put("types", names(server.types))
        values.put("maps", server.maps)
        values.put("since", server.from)
        values.put("paused", server.paused)
        writableDatabase.update("server", values, "id = ?", arrayOf("${server.id}"))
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

    fun copies(): List<SentCopy> =
        readableDatabase.all("SELECT id, time, url, user_id, types, first, last FROM copy ORDER BY id DESC") {
            SentCopy(
                getLong(0), getLong(1), getString(2), getString(3), types(getString(4)), getLong(5)..getLong(6),
            )
        }

    fun add(copy: SentCopy) = writableDatabase.transaction {
        execSQL(
            "INSERT INTO copy (time, url, user_id, types, first, last) VALUES (?, ?, ?, ?, ?, ?)",
            arrayOf<Any>(copy.time, copy.url, copy.userID, names(copy.types), copy.period.first, copy.period.last),
        )
    }

    fun remove(copy: SentCopy) {
        writableDatabase.delete("copy", "id = ?", arrayOf("${copy.id}"))
    }

    // Businesses

    fun members(): Map<Long, Membership> = readableDatabase.all("SELECT server, state FROM member ORDER BY server") {
        getLong(0) to json.decodeFromString(Membership.serializer(), getString(1))
    }.toMap()

    fun member(id: Long): Membership? = readableDatabase.first("SELECT state FROM member WHERE server = ?", id) {
        json.decodeFromString(Membership.serializer(), getString(0))
    }

    /** Joining again as the same person is the connection there was. */
    fun addMember(membership: Membership, memberToken: String, serverToken: String): Long {
        val server = membership.connection.server
        var id = 0L
        writableDatabase.transaction {
            execSQL("DELETE FROM server WHERE url = ? AND user_id = ?", arrayOf<Any>(server.url, server.user))
            execSQL(
                "INSERT INTO server (url, user_id, token, types, maps) VALUES (?, ?, ?, '', 0)",
                arrayOf<Any>(server.url, server.user, TokenVault.seal(serverToken)),
            )
            id = first("SELECT last_insert_rowid()") { getLong(0) }!!
            execSQL(
                "INSERT INTO member VALUES (?, ?, ?)",
                arrayOf<Any>(id, json.encodeToString(Membership.serializer(), membership), TokenVault.seal(memberToken)),
            )
        }
        return id
    }

    fun write(id: Long, membership: Membership) = writableDatabase.transaction {
        val server = membership.connection.server
        execSQL("UPDATE member SET state = ? WHERE server = ?", arrayOf<Any>(json.encodeToString(Membership.serializer(), membership), id))
        // The business can move to another address.
        execSQL("UPDATE server SET url = ? WHERE id = ? AND url <> ?", arrayOf<Any>(server.url, id, server.url))
    }

    fun memberToken(id: Long): String? =
        readableDatabase.first("SELECT token FROM member WHERE server = ? AND token IS NOT NULL", id) { getBlob(0) }?.let(TokenVault::open)

    fun serverToken(id: Long): String? =
        readableDatabase.first("SELECT token FROM server WHERE id = ?", id) { getBlob(0) }?.let(TokenVault::open)

    fun setServerToken(id: Long, token: String) =
        writableDatabase.execSQL("UPDATE server SET token = ? WHERE id = ?", arrayOf<Any>(TokenVault.seal(token), id))

    fun forgetTokens(id: Long) = writableDatabase.transaction {
        execSQL("UPDATE member SET token = NULL WHERE server = ?", arrayOf<Any>(id))
        execSQL("UPDATE server SET token = ? WHERE id = ?", arrayOf<Any>(TokenVault.seal(""), id))
    }

    fun removeMember(id: Long) {
        writableDatabase.delete("server", "id = ? AND id IN (SELECT server FROM member)", arrayOf("$id"))
    }

    fun application(): Application? = readableDatabase.first("SELECT state FROM application") {
        json.decodeFromString(Application.serializer(), getString(0))
    }

    fun save(application: Application?) = writableDatabase.transaction {
        execSQL("DELETE FROM application")
        if (application != null) {
            execSQL("INSERT INTO application VALUES (?)", arrayOf<Any>(json.encodeToString(Application.serializer(), application)))
        }
    }

    private val json = Json { ignoreUnknownKeys = true }

    private fun names(types: Set<RecordType>) = types.joinToString(",") { it.wire }

    private fun types(names: String): Set<RecordType> =
        names.split(',').let { all -> offered.filterTo(LinkedHashSet()) { it.wire in all } }

    fun store(server: Server): SyncStore = store(server.id)

    fun store(id: Long): SyncStore = Store(id)

    fun totals(server: Server): DayTotalsStore = totals(server.id)

    fun totals(id: Long): DayTotalsStore = DatabaseDayTotals(this, id)

    fun waitingRoutes(id: Long): List<String> =
        readableDatabase.all("SELECT record_id FROM waiting_route WHERE server = ? ORDER BY rowid", id) { getString(0) }

    private inner class Store(private val server: Long) : SyncStore {
        override suspend fun progress(type: String) = withContext(Dispatchers.IO) {
            readableDatabase.first(
                """SELECT changes_token, read_back_to, history_complete, had_history_access, records_sent,
                          history_from, compare_before
                   FROM progress WHERE server = ? AND type = ?""",
                server, type,
            ) {
                TypeProgress(
                    changesToken = getString(0),
                    readBackTo = if (isNull(1)) null else getLong(1),
                    historyComplete = getInt(2) == 1,
                    historyFrom = if (isNull(5)) null else getLong(5),
                    hadHistoryAccess = getInt(3) == 1,
                    recordsSent = getLong(4),
                    compareBefore = if (isNull(6)) null else getLong(6),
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
                    "INSERT OR REPLACE INTO progress VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
                    arrayOf<Any?>(
                        server, type, progress.changesToken, progress.readBackTo,
                        if (progress.historyComplete) 1 else 0, progress.historyFrom, if (progress.hadHistoryAccess) 1 else 0,
                        progress.recordsSent, progress.compareBefore,
                    ),
                )
                routesSettled.forEach { settle(it) }
                routesToSend.forEach {
                    execSQL("INSERT OR IGNORE INTO waiting_route VALUES (?, ?)", arrayOf<Any>(server, it))
                }
            }
        }

        override suspend fun waitingRoutes() = withContext(Dispatchers.IO) { waitingRoutes(server) }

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

internal fun <T> SQLiteDatabase.first(sql: String, vararg arguments: Any, read: Cursor.() -> T): T? =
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

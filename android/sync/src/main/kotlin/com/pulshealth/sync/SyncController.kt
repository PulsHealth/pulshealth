package com.pulshealth.sync

import android.content.Context
import android.util.Log
import androidx.health.connect.client.records.ExerciseRoute
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.HttpRecordsServer
import com.pulshealth.core.PairingCode
import com.pulshealth.core.RecordType
import com.pulshealth.core.Sender
import com.pulshealth.core.ServerException
import com.pulshealth.core.SourceBusyException
import com.pulshealth.core.SyncEngine
import com.pulshealth.core.SyncReason
import com.pulshealth.core.SyncReport
import com.pulshealth.core.TypeProgress
import java.util.TimeZone
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

enum class SyncProblem {
    UNREACHABLE,
    NOT_TRUSTED,
    WRONG_TOKEN,
    WRONG_USER,
    NEEDS_UPDATE,
    REFUSED,
    BUSY,
    /** The encrypted token can no longer be read: connect again. */
    TOKEN_LOST,
    HEALTH_CONNECT,
    HEALTH_CONNECT_BUSY,
    NO_BACKGROUND_ACCESS,
    /** Some records were refused; everything else was stored. */
    SOME_REJECTED,
}

data class SyncState(
    val loaded: Boolean = false,
    val healthConnect: Boolean = true,
    val access: HealthAccess = HealthAccess(emptySet(), background = false, history = false),
    val servers: List<ServerState> = emptyList(),
)

/** One server and how far it has come. */
data class ServerState(
    val server: Server,
    val progress: Map<RecordType, TypeProgress>,
    val waitingRoutes: List<String>,
    val runs: List<RunEntry>,
    val syncing: Boolean,
)

/** The one place both the screen and background work go through. */
class SyncController(context: Context, private val clientVersion: String) {
    private val context = context.applicationContext
    private val database = SyncDatabase(this.context)
    private val source = HealthConnectSource(this.context)
    private val mutable = MutableStateFlow(SyncState())
    val state: StateFlow<SyncState> = mutable.asStateFlow()

    /** One engine per server for the life of the app: its lock keeps uploads in turn. */
    private val engines = ConcurrentHashMap<Long, SyncEngine>()

    /** One run at a time for all servers, because Health Connect limits how much an app may ask. */
    private val turn = Mutex()

    @Volatile private var syncing: Long? = null

    suspend fun refresh() = withContext(Dispatchers.IO) {
        val available = HealthConnectSource.isAvailable(context)
        val access = if (available) runCatching { source.access() }.getOrNull() else null
        val servers = database.servers().map { server ->
            val store = database.store(server)
            ServerState(
                server,
                progress = server.types.associateWith { store.progress(it.wire) },
                waitingRoutes = store.waitingRoutes(),
                runs = database.runs(server),
                syncing = server.id == syncing,
            )
        }
        mutable.update { SyncState(loaded = true, available, access ?: it.access, servers) }
    }

    /**
     * Asks the server first; it is saved only once it has answered for this
     * token. Every other server goes on as before.
     */
    suspend fun connect(code: PairingCode, types: Set<RecordType>): Connection = withContext(Dispatchers.IO) {
        try {
            http(code.serverURL, code.token, code.userID, retries = 0).requireRecords()
        } catch (e: ServerException) {
            return@withContext Connection.Failed(problem(e))
        }
        val id = database.save(code, types)
        engines.remove(id)
        SyncWorker.schedule(context)
        refresh()
        Connection.Made(id)
    }

    sealed interface Connection {
        data class Made(val server: Long) : Connection
        data class Failed(val problem: SyncProblem) : Connection
    }

    /**
     * Changes a server's name, types or pause. Not held up by a run, which asks
     * again before each upload.
     */
    suspend fun update(id: Long, change: (Server) -> Server) = withContext(Dispatchers.IO) {
        database.servers().find { it.id == id }?.let { database.update(change(it)) }
        refresh()
    }

    /** Nothing more is sent once this returns. */
    suspend fun disconnect(id: Long) = withContext(Dispatchers.IO) {
        update(id) { it.copy(paused = true) }
        turn.withLock {
            database.servers().find { it.id == id }?.let(database::remove)
            engines.remove(id)
            if (database.servers().isEmpty()) SyncWorker.cancel(context)
        }
        refresh()
    }

    /** One server, or all of them. False when it is worth trying again soon. */
    suspend fun sync(reason: SyncReason, only: Long? = null): Boolean = turn.withLock {
        val servers = withContext(Dispatchers.IO) { database.servers() }
        var finished = true
        for (server in servers) {
            if (only == null || server.id == only) finished = sync(server, reason) && finished
        }
        finished
    }

    private fun mayGet(id: Long, type: String): Boolean {
        val server = database.servers().find { it.id == id }
        return server != null && !server.paused && server.types.any { it.wire == type }
    }

    private suspend fun sync(server: Server, reason: SyncReason): Boolean {
        if (server.paused) return true
        syncing = server.id
        refresh()
        try {
            val engine = engine(server)
            if (engine == null) {
                log(server, reason, SyncReport(), SyncProblem.TOKEN_LOST, null)
                return true
            }
            val report = engine.sync(server.types.map { it.wire }, reason)
            val failure = report.failure
            val problem = when {
                report.needsBackgroundAccess -> SyncProblem.NO_BACKGROUND_ACCESS
                failure != null -> problem(failure)
                report.rejected.isNotEmpty() -> SyncProblem.SOME_REJECTED
                else -> null
            }
            val detail = (failure as? ServerException)?.detail
                ?: report.rejected.firstOrNull()?.error
                ?: failure?.let { it.javaClass.simpleName }
            log(server, reason, report, problem, detail)
            return problem !in setOf(SyncProblem.UNREACHABLE, SyncProblem.BUSY, SyncProblem.HEALTH_CONNECT_BUSY)
        } finally {
            syncing = null
            withContext(NonCancellable) { refresh() }
        }
    }

    /** One map, just allowed in Android's own screen. Null when it was not. */
    suspend fun send(id: Long, recordID: String, route: ExerciseRoute?) {
        if (route == null) return
        turn.withLock {
            val server = withContext(Dispatchers.IO) { database.servers().find { it.id == id } } ?: return
            try {
                engine(server)?.sendAllowedRoute(route.toRoute(recordID), SyncReason.MANUAL)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                log(server, SyncReason.MANUAL, SyncReport(stopped = e), problem(e), (e as? ServerException)?.detail)
            }
        }
        refresh()
    }

    private suspend fun engine(server: Server): SyncEngine? = withContext(Dispatchers.IO) {
        engines[server.id] ?: database.token(server)?.let { token ->
            SyncEngine(source, database.store(server), http(server.url, token, server.userID), maySend = { type ->
                withContext(Dispatchers.IO) { mayGet(server.id, type) }
            })
                .also { engines[server.id] = it }
        }
    }

    private fun http(url: String, token: String, userID: String, retries: Int = 4) = HttpRecordsServer(
        url, token, userID, Sender(database.deviceID(), clientVersion, TimeZone.getDefault().id), retries,
    )

    private suspend fun log(
        server: Server,
        reason: SyncReason,
        report: SyncReport,
        problem: SyncProblem?,
        detail: String?,
    ) = withContext(Dispatchers.IO) {
        // Counts only; e2e/run.py reads this line.
        Log.i("PulsSync", "${reason.wire}: sent ${report.sent}, deleted ${report.deleted}, problem ${problem?.name}")
        database.add(
            server,
            RunEntry(
                System.currentTimeMillis(), reason.wire, report.sent, report.deleted,
                report.types.values.sumOf { it.routes }, problem?.name, detail,
            ),
        )
    }

    private fun problem(failure: Throwable): SyncProblem = when (failure) {
        is ServerException -> when (failure.problem) {
            ServerException.Problem.UNREACHABLE -> SyncProblem.UNREACHABLE
            ServerException.Problem.NOT_TRUSTED -> SyncProblem.NOT_TRUSTED
            ServerException.Problem.WRONG_TOKEN -> SyncProblem.WRONG_TOKEN
            ServerException.Problem.WRONG_USER -> SyncProblem.WRONG_USER
            ServerException.Problem.NEEDS_UPDATE -> SyncProblem.NEEDS_UPDATE
            ServerException.Problem.REFUSED -> SyncProblem.REFUSED
            ServerException.Problem.BUSY -> SyncProblem.BUSY
        }
        is SourceBusyException -> SyncProblem.HEALTH_CONNECT_BUSY
        else -> SyncProblem.HEALTH_CONNECT
    }
}

/** The app's one controller, for work that Android starts without a screen. */
interface SyncHost {
    val sync: SyncController
}

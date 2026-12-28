package com.pulshealth.sync

import android.content.Context
import android.util.Log
import androidx.health.connect.client.records.ExerciseRoute
import com.pulshealth.core.Account
import com.pulshealth.core.Choice
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.HttpRecordsServer
import com.pulshealth.core.Link
import com.pulshealth.core.OneCopy
import com.pulshealth.core.PairingCode
import com.pulshealth.core.Profile
import com.pulshealth.core.RecordType
import com.pulshealth.core.RecordsServer
import com.pulshealth.core.Sender
import com.pulshealth.core.ServerException
import com.pulshealth.core.SourceBusyException
import com.pulshealth.core.SyncEngine
import com.pulshealth.core.SyncReason
import com.pulshealth.core.SyncReport
import com.pulshealth.core.TypeProgress
import com.pulshealth.core.export.AggregateSeries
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
    val copies: List<SentCopy> = emptyList(),
    val members: List<MemberState> = emptyList(),
    val sharings: List<SharingState> = emptyList(),
    val profile: Profile = Profile(),
)

/** One server and how far it has come. */
data class ServerState(
    val server: Server,
    val progress: Map<RecordType, TypeProgress>,
    val waitingRoutes: List<String>,
    val runs: List<RunEntry>,
    val syncing: Boolean,
    val types: Map<RecordType, TypeStatus> = emptyMap(),
    val aggregates: Map<AggregateSeries, TypeStatus> = emptyMap(),
) {
    val syncedAt: Long? get() = (types.values + aggregates.values).mapNotNull { it.syncedAt }.maxOrNull()
}

/** The one place both the screen and background work go through. */
class SyncController(
    context: Context,
    private val clientVersion: String,
    private val onScreen: OnScreen,
    /** The PulsHealth server, for requests that it collects. */
    account: Account,
    /** Hears of every change of a server and the end of every sync, also while no screen is open. */
    private val onSettled: suspend (List<ServerState>) -> Unit = {},
) {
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

    val memberships: Memberships = Memberships(this.context, database, source, ::values, turn, clientVersion, ::refresh)
    val sharings: Sharings = Sharings(this.context, database, source, ::values, turn, account, ::refresh)

    private fun values() = HealthConnectExportSource(context, onScreen)

    suspend fun refresh() = withContext(Dispatchers.IO) {
        val available = HealthConnectSource.isAvailable(context)
        val access = if (available) runCatching { source.access() }.getOrNull() else null
        val servers = database.servers().map { server ->
            val store = database.store(server)
            val statuses = database.statuses(server)
            ServerState(
                server,
                progress = server.types.associateWith { store.progress(it.wire) },
                waitingRoutes = store.waitingRoutes(),
                runs = database.runs(server),
                syncing = server.id == syncing,
                types = server.types.associateWith { statuses[it.wire] ?: TypeStatus() },
                aggregates = server.aggregates.associateWith { statuses[it.key] ?: TypeStatus() },
            )
        }
        mutable.update {
            SyncState(
                loaded = true, available, access ?: it.access, servers, database.copies(), memberships.states(), sharings.states(), database.profile(),
            )
        }
    }

    private suspend fun settle() {
        refresh()
        onSettled(state.value.servers)
    }

    /**
     * Asks the server first; it is saved only once it has answered for this
     * token. Every other server goes on as before. One that is connected
     * already keeps its first day, whatever [from] says, and its aggregates when
     * [aggregates] is left out.
     */
    suspend fun connect(
        code: PairingCode, types: Set<RecordType>, maps: Boolean, from: Long?, aggregates: Set<AggregateSeries>? = null,
    ): Connection = withContext(Dispatchers.IO) {
        val features = try {
            http(code.serverURL, code.token, code.userID, retries = 0).requireRecords()
        } catch (e: ServerException) {
            return@withContext Connection.Failed(problem(e))
        }
        val id = database.save(code, types, maps, from)
        database.servers().find { it.id == id }?.let { server ->
            if (aggregates != null) database.update(server.copy(aggregates = aggregates))
            database.save(server, features)
        }
        engines.remove(id)
        SyncWorker.schedule(context)
        settle()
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
        settle()
    }

    /** Asks a server whether it still takes this phone's data. Null when it does. */
    suspend fun test(id: Long): SyncProblem? = withContext(Dispatchers.IO) {
        val server = database.servers().find { it.id == id } ?: return@withContext null
        val token = database.token(server) ?: return@withContext SyncProblem.TOKEN_LOST
        try {
            database.save(server, http(server.url, token, server.userID, retries = 0).requireRecords())
            refresh()
            null
        } catch (e: ServerException) {
            problem(e)
        }
    }

    /** Everything again, or all of one type. The server skips what it has. */
    suspend fun sendAgain(id: Long, only: RecordType? = null): Boolean {
        turn.withLock {
            withContext(Dispatchers.IO) {
                database.servers().find { it.id == id }?.let { database.startOver(it, only) }
            }
        }
        return sync(SyncReason.MANUAL, id, only)
    }

    /** Nothing more is sent once this returns. */
    suspend fun disconnect(id: Long) = withContext(Dispatchers.IO) {
        update(id) { it.copy(paused = true) }
        turn.withLock {
            database.servers().find { it.id == id }?.let(database::remove)
            engines.remove(id)
            if (database.isUnused()) SyncWorker.cancel(context)
        }
        settle()
    }

    /** One server, or all of them. False when it is worth trying again soon. */
    suspend fun sync(reason: SyncReason, only: Long? = null, type: RecordType? = null): Boolean = turn.withLock {
        val servers = withContext(Dispatchers.IO) { database.servers() }
        var finished = true
        for (server in servers) {
            if (only == null || server.id == only) finished = sync(server, reason, type) && finished
        }
        if (only == null) finished = memberships.sync(reason) && sharings.sync(reason) && finished
        onSettled(state.value.servers)
        finished
    }

    suspend fun syncMember(id: Long) = turn.withLock { memberships.sync(SyncReason.MANUAL, id) }

    suspend fun syncSharing(id: Long) = turn.withLock { sharings.sync(SyncReason.MANUAL, id) }

    /** What a server gets now, which a run asks again before each upload. */
    private suspend fun choice(id: Long): Choice = withContext(Dispatchers.IO) {
        val server = database.servers().find { it.id == id }?.takeIf { !it.paused }
            ?: return@withContext Choice(emptySet())
        Choice(server.types.mapTo(LinkedHashSet()) { it.wire }, server.maps, server.from, server.aggregates)
    }

    private suspend fun sync(server: Server, reason: SyncReason, type: RecordType?): Boolean {
        if (server.paused) return true
        val began = System.currentTimeMillis()
        syncing = server.id
        refresh()
        try {
            val engine = engine(server)
            if (engine == null) {
                log(server, reason, SyncReport(), SyncProblem.TOKEN_LOST, null, began)
                return true
            }
            var report = engine.sync(reason, type?.wire)
            report.features?.takeIf { it != server.features }?.let { features -> withContext(Dispatchers.IO) { database.save(server, features) } }
            if (report.stopped == null && RecordsServer.PROFILE in report.features.orEmpty()) {
                try {
                    sendProfile(server.id, engine, reason)
                } catch (e: ServerException) {
                    report = report.copy(stopped = e)
                }
            }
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
            log(server, reason, report, problem, detail, began)
            return problem !in setOf(SyncProblem.UNREACHABLE, SyncProblem.BUSY, SyncProblem.HEALTH_CONNECT_BUSY)
        } finally {
            syncing = null
            withContext(NonCancellable) { refresh() }
        }
    }

    /** Only when it changed since this server had it. */
    private suspend fun sendProfile(id: Long, engine: SyncEngine, reason: SyncReason) = withContext(Dispatchers.IO) {
        val server = database.servers().find { it.id == id && !it.paused && it.getsProfile } ?: return@withContext
        val profile = database.profile()
        if (!database.lacks(server, profile)) return@withContext
        engine.sendProfile(profile, reason)
        database.confirm(server, profile)
    }

    /** Saves what the person says about themselves, and which servers may have it. */
    suspend fun save(profile: Profile, servers: Set<Long>) {
        withContext(Dispatchers.IO) {
            database.save(profile)
            for (server in database.servers()) database.update(server.copy(getsProfile = server.id in servers))
        }
        settle()
    }

    /** More of them than [state] holds, newest first. */
    suspend fun runs(id: Long): List<RunEntry> = withContext(Dispatchers.IO) {
        database.servers().find { it.id == id }?.let { database.runs(it, limit = 500) }.orEmpty()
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
                log(server, SyncReason.MANUAL, SyncReport(stopped = e), problem(e), (e as? ServerException)?.detail, System.currentTimeMillis())
            }
        }
        refresh()
    }

    private suspend fun engine(server: Server): SyncEngine? = withContext(Dispatchers.IO) {
        engines[server.id] ?: database.token(server)?.let { token ->
            val http = http(server.url, token, server.userID)
            SyncEngine(
                source, database.store(server), http, totals = database.totals(server),
                values = ::values, aggregates = database.aggregates(server),
            ) { choice(server.id) }.also { engines[server.id] = it }
        }
    }

    /** Whether this phone may ask others to send their data to a server. */
    suspend fun canAsk(server: Server): CanAsk = withContext(Dispatchers.IO) {
        if (server.paused) return@withContext CanAsk.PAUSED
        val token = database.token(server) ?: return@withContext CanAsk.UNREACHABLE
        try {
            when {
                http(server.url, token, server.userID, retries = 0).takesRequests() -> CanAsk.YES
                server.userID == PairingCode.OWNER -> CanAsk.NEEDS_UPDATE
                else -> CanAsk.NOT_OWNER
            }
        } catch (_: ServerException) {
            CanAsk.UNREACHABLE
        }
    }

    enum class CanAsk { YES, PAUSED, UNREACHABLE, NEEDS_UPDATE, NOT_OWNER }

    sealed interface Invitation {
        /** Of a new user of the server, never this phone's own. */
        data class Made(val code: PairingCode) : Invitation
        data class Failed(val problem: SyncProblem) : Invitation
    }

    /** Has a server make a user and a token for one person who is asked for data. */
    suspend fun invite(server: Server): Invitation = withContext(Dispatchers.IO) {
        val token = database.token(server) ?: return@withContext Invitation.Failed(SyncProblem.TOKEN_LOST)
        try {
            // Once: a second try would make a second person.
            Invitation.Made(http(server.url, token, server.userID, retries = 0).invite())
        } catch (e: ServerException) {
            Invitation.Failed(problem(e))
        }
    }

    /** A copy for a one-time link, which sends nothing until its `send`. */
    suspend fun copy(link: Link.Once, types: Set<RecordType>, maps: Boolean, period: LongRange) =
        withContext(Dispatchers.IO) {
            val code = link.code
            val device = OneCopy.deviceID(database.deviceID(), code.token)
            OneCopy(source, http(code.serverURL, code.token, code.userID, device = device), types.map { it.wire }, maps, period)
        }

    /** Sends it, or the rest of it. Null once all of it has arrived. */
    suspend fun send(copy: OneCopy, onProgress: (Int) -> Unit): SyncProblem? = turn.withLock {
        try {
            copy.send(onProgress)
            null
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            problem(e)
        }
    }

    /** One map, just allowed in Android's own screen. */
    suspend fun send(copy: OneCopy, route: ExerciseRoute, recordID: String): SyncProblem? = try {
        copy.send(route.toRoute(recordID))
        null
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        problem(e)
    }

    suspend fun remember(copy: SentCopy) = withContext(Dispatchers.IO) {
        database.add(copy)
        refresh()
    }

    suspend fun forget(copy: SentCopy) = withContext(Dispatchers.IO) {
        database.remove(copy)
        refresh()
    }

    private fun http(
        url: String,
        token: String,
        userID: String,
        retries: Int = 4,
        device: String = database.deviceID(),
    ) = HttpRecordsServer(
        url, token, userID, Sender(device, clientVersion, TimeZone.getDefault().id), retries,
    )

    private suspend fun log(
        server: Server,
        reason: SyncReason,
        report: SyncReport,
        problem: SyncProblem?,
        detail: String?,
        began: Long,
    ) = withContext(Dispatchers.IO) {
        val now = System.currentTimeMillis()
        // Counts only; e2e/run.py reads this line.
        Log.i("PulsSync", "${reason.wire}: sent ${report.sent}, deleted ${report.deleted}, problem ${problem?.name}")
        database.add(
            server,
            RunEntry(
                now, reason.wire, report.sent, report.deleted, report.types.values.sumOf { it.routes }, problem?.name, detail,
                duration = now - began, types = report.types.filterValues { it.sent > 0 }.mapValues { it.value.sent },
                values = report.values,
            ),
        )
        database.save(
            server,
            (report.types + report.aggregates.mapKeys { it.key.key }).filterValues { !it.noAccess }.mapValues { (_, type) ->
                val failure = type.failure
                if (failure == null) TypeStatus(syncedAt = now)
                else TypeStatus(null, problem(failure).name, now, (failure as? ServerException)?.detail)
            },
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

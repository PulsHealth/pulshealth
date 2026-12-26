package com.pulshealth.core.member

import com.pulshealth.core.AggregateStore
import com.pulshealth.core.DayTotalsStore
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.RecordSource
import com.pulshealth.core.RecordType
import com.pulshealth.core.RecordsServer
import com.pulshealth.core.ServerException
import com.pulshealth.core.SyncEngine
import com.pulshealth.core.SyncReason
import com.pulshealth.core.SyncReport
import com.pulshealth.core.SyncStore
import com.pulshealth.core.Upload
import com.pulshealth.core.UploadAnswer
import com.pulshealth.core.WorkoutRoute
import com.pulshealth.core.export.ExportSource
import com.pulshealth.core.member.MemberClient.Change
import com.pulshealth.core.member.Membership.Phase
import java.time.Instant
import java.time.ZoneId
import java.util.UUID
import kotlinx.coroutines.sync.Mutex

/** Where a [Membership] is kept, and its two tokens. */
interface MemberStore {
    fun read(): Membership
    fun write(membership: Membership)

    /** For PulsHealth, which never gets a reading. */
    val memberToken: String?

    /** For the business's server, which gets them. Null until the business approved the person. */
    var serverToken: String?

    /** There is nothing left to say with them. */
    fun forgetTokens()
}

/**
 * One connection to a business: a sync of its own that sends to the business's
 * server, and the check-ins that tell PulsHealth how much was sent. It shares no
 * progress with the person's own servers. Uploads pass through [Uploads], which
 * lets out only what the person agreed to.
 */
class MemberSync(
    private val store: MemberStore,
    private val client: MemberClient,
    private val source: RecordSource,
    private val progress: SyncStore,
    totals: DayTotalsStore,
    private val aggregates: AggregateStore,
    phoneID: String,
    private val facts: Facts,
    private val now: () -> Long = System::currentTimeMillis,
    /** Where values are read. */
    values: (() -> ExportSource)? = null,
    /** The business's server, for a phone that calls itself `device`. */
    private val server: (Connection.Server, device: String) -> RecordsServer,
) {
    /** What a check-in says about the app and the phone. */
    data class Facts(val appVersion: String, val system: String)

    val membership get() = store.read()
    private val ids = MemberIDs(phoneID, membership.connection.server.user)
    private val engine = SyncEngine(
        source, progress, Uploads(), totals = totals, now = { Instant.ofEpochMilli(now()).atZone(ZoneId.systemDefault()) },
        values = values, aggregates = aggregates,
    ) {
        ask()
        membership.choice(now())
    }

    /** One conversation with PulsHealth at a time. */
    private val talking = Mutex()
    private var lastAsked = 0L

    @Synchronized
    private fun update(change: (Membership) -> Membership) {
        val before = store.read()
        val after = change(before)
        if (after != before) store.write(after)
    }

    /** Sends what is new, then checks in. Null when nothing may be sent. */
    suspend fun sync(reason: SyncReason): SyncReport? {
        if (membership.phase == Phase.LEFT) {
            finishLeaving()
            return null
        }
        // It may have been approved, or gone on, since.
        if (!membership.isSending(now())) checkIn()
        if (!membership.isSending(now())) return null
        val report = engine.sync(reason)
        val access = if (report.needsBackgroundAccess || report.stopped != null) null else source.access()
        val done = access != null && report.failure == null && isComplete(access)
        val news = membership.let { it.counts.isNotEmpty() || it.outbox != null || (it.serverError ?: "") != "" }
        val quiet = reason == SyncReason.PERIODIC && !news && now() - (membership.lastCheckIn ?: 0) < QUIET
        if (!quiet || (done && membership.invitation.isOnce)) checkIn(access, finished = done && membership.invitation.isOnce)
        return report
    }

    suspend fun send(route: WorkoutRoute) = engine.sendAllowedRoute(route, SyncReason.MANUAL)

    /** Whether everything that can be read was sent. What the person does not allow can't hold it up for ever. */
    private suspend fun isComplete(access: HealthAccess): Boolean {
        val types = membership.recorded.keys.map { it.wire }.filter { it in access.types }
        val values = membership.values.keys.filter { it.type in access.types }
        return (types.isNotEmpty() || values.isNotEmpty()) && types.all { progress.progress(it).historyComplete } &&
            // A series without any record never gets as far as being complete.
            values.all { aggregates.progress(it).let { sent -> sent.complete || (sent.through == null && isEmpty(it.type)) } }
    }

    // What leaves the phone

    private inner class Uploads : RecordsServer {
        private fun current() = store.serverToken?.takeIf { it.isNotEmpty() }?.let {
            server(membership.connection.server.copy(token = it), ids.device)
        } ?: throw ServerException(ServerException.Problem.WRONG_TOKEN)

        override suspend fun requireRecords() = trying { it.requireRecords() }

        override suspend fun send(upload: Upload, reason: String): UploadAnswer {
            val trimmed = membership.trimmed(upload, ZoneId.systemDefault())
            if (trimmed.isEmpty) return UploadAnswer()
            val theirs = trimmed.copy(
                records = trimmed.records.map { it.copy(id = ids.theirs(it.id)) },
                routes = trimmed.routes.map { it.copy(recordID = ids.theirs(it.recordID)) },
                deletions = trimmed.deletions.map(ids::theirs),
            )
            val answer = trying { it.send(theirs, reason) }
            val rejected = answer.rejected.map { it.copy(id = ids.ours(it.id)) }
            val refused = rejected.mapTo(HashSet()) { it.id }
            val stored = trimmed.copy(records = trimmed.records.filter { it.id !in refused })
            update { it.counted(stored, answer.bytes, now()) }
            if (now() - (membership.lastCheckIn ?: 0) > ON_THE_WAY) checkIn()
            return answer.copy(rejected = rejected)
        }

        override suspend fun recordIDs(type: String, from: Long, until: Long) =
            trying { it.recordIDs(type, from, until) }.mapTo(HashSet(), ids::ours)

        private suspend fun <T> trying(action: suspend (RecordsServer) -> T): T {
            val token = store.serverToken
            try {
                return action(current()).also { update { it.copy(serverError = null) } }
            } catch (e: ServerException) {
                val reason = when (e.problem) {
                    ServerException.Problem.WRONG_TOKEN, ServerException.Problem.WRONG_USER -> "unauthorized"
                    ServerException.Problem.UNREACHABLE -> "unreachable"
                    else -> "error"
                }
                update { it.copy(serverError = reason) }
                if (reason != "unauthorized") throw e
                // The business may have replaced its key. A check-in answers with the new token.
                checkIn()
                if (!membership.isSending(now()) || store.serverToken == token) throw e
                return action(current()).also { update { it.copy(serverError = null) } }
            }
        }
    }

    /**
     * The business may have paused or removed this person meanwhile. Without an
     * answer the upload goes on: PulsHealth being away stops nobody's data.
     */
    private suspend fun ask() {
        val token = store.memberToken ?: return
        if (membership.phase != Phase.ACTIVE || now() - lastAsked < ASKED_EVERY) return
        talk { take(client.connection(token)) }
        if (membership.change != null || membership.untoldSelection != null) checkIn()
    }

    // Checking in

    /** Nothing is lost when it fails, or when one is on its way already: the next one says it. */
    private suspend fun talk(action: suspend () -> Unit) {
        if (!talking.tryLock()) return
        try {
            lastAsked = now()
            action()
        } catch (e: MemberRefusal) {
            take(e)
        } catch (_: ServerException) {
        } finally {
            talking.unlock()
        }
    }

    /** Tells PulsHealth what was sent, and takes its answer: a new token, a pause, the end. */
    suspend fun checkIn(access: HealthAccess? = null, finished: Boolean = false) = talk {
        val token = store.memberToken ?: return@talk
        if (membership.phase == Phase.PLAN_ENDED) {
            // Answers only once the business has a plan again.
            val connection = client.connection(token)
            update { if (it.phase == Phase.PLAN_ENDED) it.copy(phase = Phase.ACTIVE) else it }
            return@talk take(connection)
        }
        membership.change?.let { confirm(it, token) }
        membership.untoldSelection?.let { confirm(it, token) }
        membership.outbox?.let { post(it, token) }
        if (membership.phase != Phase.ACTIVE) return@talk
        val empty = access?.let { emptyItems(it) }
        var next: CheckIn? = null
        // At once, so that nothing confirmed in between is missed.
        update { now ->
            next = compose(now, empty, access, finished)
            now.copy(counts = emptyMap(), outbox = next)
        }
        post(next!!, token)
        if (finished) end()
    }

    private fun compose(membership: Membership, empty: Map<String, Boolean>?, access: HealthAccess?, finished: Boolean) = CheckIn(
        id = UUID.randomUUID().toString(),
        types = membership.counts.filterKeys { it in membership.connection.selection }.map { (key, count) ->
            CheckIn.Entry(key, count.records, count.bytes, membership.sent[key])
        } + empty.orEmpty().filterKeys { it !in membership.counts && it in membership.connection.selection }.map { (key, isEmpty) ->
            CheckIn.Entry(key, empty = isEmpty.takeIf { it })
        },
        appVersion = facts.appVersion, iosVersion = facts.system,
        backgroundRefresh = access?.background, serverError = membership.serverError, finished = finished,
    )

    /** Which items have nothing at all, also because the person does not allow it. */
    private suspend fun emptyItems(access: HealthAccess): Map<String, Boolean> = buildMap {
        val items = membership.recorded.entries.flatMap { (type, items) -> items.map { it.key to type.wire } } +
            membership.values.map { (series, item) -> item.key to series.type }
        for ((type, keys) in items.groupBy({ it.second }, { it.first })) {
            if (keys.all { it in membership.counts }) continue
            val empty = type !in access.types || isEmpty(type)
            keys.forEach { put(it, empty) }
        }
    }

    private suspend fun isEmpty(type: String) = source.history(type, null, null, membership.connection.historyStart).records.isEmpty()

    private suspend fun post(checkIn: CheckIn, token: String) {
        val answer = client.checkIn(token, checkIn)
        update { it.copy(outbox = null, lastCheckIn = now()) }
        take(answer)
    }

    /** An answer that arrives after the person left changes nothing. */
    private suspend fun take(connection: Connection) {
        val before = membership
        if (before.isOver) return
        if (connection.server.token.isNotEmpty()) store.serverToken = connection.server.token
        update {
            it.copy(connection = connection.withoutToken().copy(selection = it.untoldSelection ?: connection.selection))
        }
        // More of a type than before: what was left out of its records goes now.
        for ((type, items) in membership.recorded) {
            if ((before.recorded[type] ?: continue).containsAll(items)) continue
            val old = progress.progress(type.wire)
            progress.commit(type.wire, old.copy(readBackTo = null, historyComplete = false))
        }
    }

    private suspend fun take(refusal: MemberRefusal) {
        when {
            membership.isOver -> Unit
            refusal.status == 410 && refusal.code == "ended" -> {
                update { it.copy(phase = Phase.PLAN_ENDED, outbox = null, counts = emptyMap()) }
                refusal.connection?.let { take(it) }
            }
            refusal.status == 410 -> end()
            // It would be refused every time, and hold up all that follow.
            refusal.status == 400 -> update { it.copy(outbox = null) }
        }
    }

    private fun end() {
        update { if (it.phase == Phase.LEFT) it else it.copy(phase = Phase.ENDED, outbox = null, counts = emptyMap()) }
        if (membership.phase == Phase.ENDED) store.forgetTokens()
    }

    private suspend fun confirm(change: Change, token: String) {
        val answer = client.change(token, change)
        update { if (it.change == change) it.copy(change = null) else it }
        take(answer)
    }

    private suspend fun confirm(selection: List<String>, token: String) {
        val answer = try {
            client.select(token, selection)
        } catch (e: MemberRefusal) {
            if (e.status !in 400 until 410 || e.status == 401) throw e
            // The business is back, and needs an item that was turned off while
            // its plan had ended. Better nothing than that item.
            return update { it.copy(untoldSelection = null, pausedAt = now(), change = Change.PAUSE) }
        }
        update { it.copy(untoldSelection = null) }
        take(answer)
    }

    // What the person does

    /** Nothing more leaves this phone from here on, whether or not PulsHealth can be told now. */
    suspend fun pause() {
        update {
            if (it.isOver || it.pausedAt != null) it
            else it.copy(pausedAt = now(), change = if (it.phase == Phase.ACTIVE) Change.PAUSE else null)
        }
        checkIn()
    }

    /** Throws when PulsHealth knows of the pause and can't be told that it is over. */
    suspend fun resume(skipping: Boolean) {
        if (membership.change == Change.PAUSE) {
            // PulsHealth never heard of the pause.
            update { it.copy(change = null) }
        } else if (membership.phase == Phase.ACTIVE) {
            store.memberToken?.let { take(client.change(it, Change.RESUME)) }
        }
        update {
            val pause = it.pausedAt?.let { start -> Membership.Pause(start, maxOf(start, now())) }
            it.copy(pausedAt = null, skipped = if (skipping && pause != null) it.skipped + pause else it.skipped)
        }
    }

    /** Off counts at once. On counts when PulsHealth agrees, and throws when it does not. */
    suspend fun set(item: Item, on: Boolean) {
        val current = membership
        if (!current.canSwitch(item)) return
        val keys = current.connection.selection.toMutableSet().apply { if (on) add(item.key) else remove(item.key) }
        // Maps are part of workouts.
        if (current.items.none { it.key in keys && !it.isRoutes && it.type == item.type }) keys -= Item.ROUTES
        val selection = current.items.map { it.key }.filter { it in keys }
        if (selection.isEmpty()) return
        val token = store.memberToken
        if (on && current.phase == Phase.ACTIVE && token != null) return take(client.select(token, selection))
        update { it.copy(connection = it.connection.copy(selection = selection), untoldSelection = selection) }
        checkIn()
    }

    /** Stops for good. */
    suspend fun leave() {
        update { it.copy(phase = Phase.LEFT, change = if (it.isOver) null else Change.LEAVE) }
        store.serverToken = null
        finishLeaving()
    }

    /** Tells PulsHealth about a leave it has not heard of. [hasLeft] once it knows. */
    private suspend fun finishLeaving() {
        val token = store.memberToken
        if (membership.change != Change.LEAVE || token == null) return
        try {
            client.change(token, Change.LEAVE)
        } catch (e: MemberRefusal) {
            // Any answer but "later" means that there is nothing left to leave.
            if (e.status != 410 && e.status != 401) return
        } catch (_: ServerException) {
            return
        }
        update { it.copy(change = null) }
        store.forgetTokens()
    }

    /** Nothing is left to be told, so it can be forgotten. */
    val hasLeft get() = membership.let { it.phase == Phase.LEFT && it.change == null }

    companion object {
        private const val ASKED_EVERY = 60_000L
        /** A long first upload checks in this often on its way. */
        private const val ON_THE_WAY = 600_000L
        /** In the background with nothing to report, this often is enough. */
        private const val QUIET = 12 * 3_600_000L

        /** Joins, and returns the connection as it is to be stored, with its token for PulsHealth. */
        suspend fun join(application: Application, client: MemberClient, offered: Collection<RecordType>, now: Long): Result {
            val invitation = application.invitation
            val missing = invitation.collection.items.filter { it.source(offered) == null }.map { it.key }
            val joined = client.join(
                application.code,
                JoinRequest(
                    application.id, invitation.consentVersion, adult = true,
                    name = application.knownAs.takeIf { invitation.wantsName }, email = application.email,
                    code = application.knownAs.takeIf { invitation.wantsCode },
                    selection = application.selection, unavailable = missing.ifEmpty { null },
                ),
            )
            // An earlier try may have got through with something that has been
            // switched off since, and the server keeps the first one's choice.
            var connection = joined.connection
            val selection = connection.agreed.filter { it in application.selection }
            if (selection.toSet() != connection.selection.toSet()) connection = client.select(joined.token, selection)
            return Result(Membership(application, connection, now), joined.token, connection.server.token.ifEmpty { null })
        }
    }

    class Result(val membership: Membership, val memberToken: String, val serverToken: String?)
}

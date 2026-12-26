package com.pulshealth.core.sharing

import com.pulshealth.core.Account
import com.pulshealth.core.AggregateStore
import com.pulshealth.core.Choice
import com.pulshealth.core.RecordSource
import com.pulshealth.core.RecordType
import com.pulshealth.core.ServerException
import com.pulshealth.core.SyncEngine
import com.pulshealth.core.SyncReason
import com.pulshealth.core.SyncReport
import com.pulshealth.core.SyncStore
import com.pulshealth.core.export.ExportSource
import java.time.Instant
import java.time.ZoneId
import kotlinx.serialization.Serializable

/** A request this phone answers. No reading is in it. */
@Serializable
data class Sharing(
    val enrollment: Enrollment,
    /** Not sending from this phone: the person signed out, or went on with another phone. */
    val held: Boolean = false,
    /** What the person did here and PulsHealth has not been told yet. */
    val change: Change? = null,
    val lastSent: Long? = null,
    /** Why nothing arrived the last time: a [ServerException.Problem], or `reading`. */
    val problem: String? = null,
) {
    enum class Change { PAUSE, STOP, STOP_AND_DELETE }

    val request get() = enrollment.request
    val isOver get() = enrollment.isOver || change == Change.STOP || change == Change.STOP_AND_DELETE
    val isPaused get() = !isOver && (enrollment.status == "paused" || change == Change.PAUSE)

    /** What Android has of it. */
    val types: Set<RecordType> get() = enrollment.metrics.mapNotNullTo(LinkedHashSet()) { it.source(RecordType.entries) }

    internal val recorded get() = enrollment.metrics.filterNot { it.isValue }.mapNotNullTo(LinkedHashSet()) { it.source(RecordType.entries) }
    internal val values get() = enrollment.metrics.filter { it.isValue }.flatMapTo(LinkedHashSet()) { it.series() }

    fun hasEnded(now: Long) = !request.isOnce && now >= enrollment.end

    /** Whether anything may leave this phone for the request now. What the person stopped here counts at once. */
    fun isSending(now: Long) = !held && change == null && enrollment.status == "active" &&
        // The server takes what is late for a week more.
        now >= enrollment.start && now < enrollment.end + WEEK

    fun choice(now: Long) =
        if (!isSending(now)) Choice(emptySet())
        else Choice(recorded.mapTo(LinkedHashSet()) { it.wire }, maps = false, from = enrollment.start, aggregates = values, countsFromStart = true)
}

private const val WEEK = 7 * 86_400_000L

/** Where a [Sharing] is kept, and its credential, which can only add to this one request. */
interface SharingStore {
    fun read(): Sharing
    fun write(sharing: Sharing)
    var token: String?
}

/** The signed-in person's side of requests. Null [session] while nobody is. */
interface SharingAccount {
    val session: String?
    suspend fun change(session: String, id: String, action: String): Granted
    suspend fun requestDeletion(session: String, id: String): Enrollment

    /** [token] comes with what lets a phone send. */
    class Granted(val enrollment: Enrollment, val token: String?)
}

/** One answered request: a sync of its own that shares no progress with anything else. */
class SharingSync(
    private val store: SharingStore,
    private val account: SharingAccount,
    private val source: RecordSource,
    private val progress: SyncStore,
    private val sent: SentRows,
    private val aggregates: AggregateStore,
    private val now: () -> Long = System::currentTimeMillis,
    /** Where values are read. */
    values: (() -> ExportSource)? = null,
    private val server: (token: String) -> SharedPost,
) {
    val sharing get() = store.read()

    private val engine = SyncEngine(
        source, progress,
        // Read each time, since resuming brings a new credential and a new start.
        SharedServer(sent, { body ->
            server(store.token ?: throw ServerException(ServerException.Problem.WRONG_TOKEN)).post(body)
        }) { sharing.enrollment },
        now = { Instant.ofEpochMilli(now()).atZone(ZoneId.systemDefault()) }, values = values, aggregates = aggregates,
    ) { sharing.choice(now()) }

    @Synchronized
    private fun update(change: (Sharing) -> Sharing) {
        val before = store.read()
        val after = change(before)
        if (after != before) store.write(after)
    }

    /** Null when nothing may be sent. */
    suspend fun sync(reason: SyncReason): SyncReport? {
        if (!sharing.isSending(now())) return null
        val report = engine.sync(reason)
        if (report.needsBackgroundAccess) return report
        val failure = report.failure
        update {
            it.copy(
                lastSent = if (failure == null) now() else it.lastSent,
                problem = failure?.let { e -> (e as? ServerException)?.problem?.name ?: "reading" },
            )
        }
        if (failure == null && sharing.request.isOnce && isComplete()) tell("finish")
        return report
    }

    /** Whether all of one copy was sent, as far as the person allows any of it to be read. */
    private suspend fun isComplete(): Boolean {
        val access = source.access()
        // Older data may still be allowed. A week later it is over by itself.
        if (!access.history && sharing.enrollment.start < now() - READABLE) return false
        val types = sharing.recorded.map { it.wire }.filter { it in access.types }
        val values = sharing.values.filter { it.type in access.types }
        return (types.isNotEmpty() || values.isNotEmpty()) && types.all { progress.progress(it).historyComplete } &&
            // A series without any record never gets as far as being complete.
            values.all { aggregates.progress(it).let { sent -> sent.complete || (sent.through == null && isEmpty(it.type)) } }
    }

    private suspend fun isEmpty(type: String) = source.history(type, null, null, sharing.enrollment.start).records.isEmpty()

    /** What the server says about it now. Null when the signed-in account never joined it. */
    fun take(enrollment: Enrollment?) {
        // Another phone goes on with it: only the newest credential works.
        if (enrollment != null && enrollment.generation > sharing.enrollment.generation) store.token = null
        update { it.copy(enrollment = enrollment ?: it.enrollment, held = enrollment == null || store.token == null) }
    }

    /** Tells PulsHealth what it has not heard yet. False when that failed. */
    suspend fun settle(): Boolean = when (sharing.change) {
        null -> true
        Sharing.Change.PAUSE -> tell("pause")
        Sharing.Change.STOP -> tell("stop")
        Sharing.Change.STOP_AND_DELETE -> tellToDelete()
    }

    private suspend fun tell(action: String): Boolean = asking { session ->
        val granted = account.change(session, sharing.enrollment.id, action)
        take(granted)
    }

    private suspend fun tellToDelete() = asking { session ->
        val enrollment = account.requestDeletion(session, sharing.enrollment.id)
        update { it.copy(enrollment = enrollment, change = null) }
    }

    private fun take(granted: SharingAccount.Granted) {
        granted.token?.let { store.token = it }
        update { it.copy(enrollment = granted.enrollment, change = null, held = false, problem = null) }
    }

    private suspend fun asking(action: suspend (String) -> Unit): Boolean {
        val session = account.session ?: return false
        return try {
            action(session)
            true
        } catch (_: Account.SignedOut) {
            false
        } catch (_: Account.Refused) {
            // Over already, or something that can't be done any more: the next list says which.
            false
        } catch (_: ServerException) {
            false
        }
    }

    // What the person does

    /** Nothing more leaves this phone from here on, whether or not PulsHealth can be told now. */
    suspend fun pause() = stopWith(Sharing.Change.PAUSE)

    suspend fun stop(delete: Boolean) = stopWith(if (delete) Sharing.Change.STOP_AND_DELETE else Sharing.Change.STOP)

    private suspend fun stopWith(change: Sharing.Change) {
        update { if (it.enrollment.isOver && change != Sharing.Change.STOP_AND_DELETE) it else it.copy(change = change) }
        store.token = null
        settle()
    }

    /** Starts again from now. Throws when PulsHealth can't be told. */
    suspend fun resume(session: String) = take(account.change(session, sharing.enrollment.id, "resume"))

    /** Sends from this phone, not from the one that did until now. */
    suspend fun moveHere(session: String) = take(account.change(session, sharing.enrollment.id, "credential"))

    /** Signed out: what the account agreed to waits until it is back. */
    fun hold() = update { it.copy(held = true) }

    private companion object {
        /** What Health Connect shows without access to older data. */
        const val READABLE = 30 * 86_400_000L
    }
}

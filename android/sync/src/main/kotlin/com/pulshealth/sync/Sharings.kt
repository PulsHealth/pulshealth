package com.pulshealth.sync

import android.content.Context
import com.pulshealth.core.Account
import com.pulshealth.core.RecordSource
import com.pulshealth.core.RecordType
import com.pulshealth.core.ServerException
import com.pulshealth.core.SyncReason
import com.pulshealth.core.export.ExportSource
import com.pulshealth.core.sharing.Enrollment
import com.pulshealth.core.sharing.SharedLink
import com.pulshealth.core.sharing.SharedMetric
import com.pulshealth.core.sharing.SharedPost
import com.pulshealth.core.sharing.SharedRequest
import com.pulshealth.core.sharing.Sharing
import com.pulshealth.core.sharing.SharingAccount
import com.pulshealth.core.sharing.SharingStore
import com.pulshealth.core.sharing.SharingSync
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** One answered request, as a screen shows it. */
data class SharingState(val id: Long, val sharing: Sharing, val syncing: Boolean)

/** The requests this phone answers through the PulsHealth server, for the account that said yes to them. */
class Sharings internal constructor(
    private val context: Context,
    private val database: SyncDatabase,
    private val source: RecordSource,
    private val values: () -> ExportSource,
    private val turn: Mutex,
    private val account: Account,
    private val onChange: suspend () -> Unit,
) {
    private val sessions = SessionStore(context)
    private val syncs = ConcurrentHashMap<Long, SharingSync>()

    @Volatile private var syncing: Long? = null

    private fun sync(id: Long): SharingSync = syncs.getOrPut(id) {
        SharingSync(
            Store(id), Signed(), source, database.store(id), database.sentRows(id), database.aggregates(id), values = values,
        ) { token -> SharedPost.http(account.site, token) }
    }

    private inner class Store(private val id: Long) : SharingStore {
        override fun read() = database.sharing(id) ?: throw IllegalStateException("The request is gone")
        override fun write(sharing: Sharing) = database.write(id, sharing)
        override var token: String?
            get() = database.serverToken(id)?.ifEmpty { null }
            set(value) = database.setServerToken(id, value.orEmpty())
    }

    private inner class Signed : SharingAccount {
        override val session get() = sessions.session
        override suspend fun change(session: String, id: String, action: String) = account.change(session, id, action)
        override suspend fun requestDeletion(session: String, id: String) = account.requestDeletion(session, id)
    }

    /** What a request asks for. Whoever made it doesn't learn that it was opened. */
    suspend fun open(link: SharedLink): SharedRequest? = account.open(link)

    /** The signed-in account's own answer to [request], from this phone or another. */
    suspend fun answer(session: String, request: SharedRequest): Enrollment? =
        account.enrollments(session).find { it.request.id == request.id }

    /** Throws [Account.Refused], [Account.SignedOut] or [ServerException] when it did not work. */
    suspend fun join(session: String, link: SharedLink, request: SharedRequest, metrics: List<SharedMetric>): Long =
        add(account.join(session, link, request, metrics))

    /** Goes on here with what the account said yes to on another phone, or before the app was installed again. */
    suspend fun moveHere(session: String, enrollment: Enrollment): Long =
        add(account.change(session, enrollment.id, if (enrollment.status == "paused") "resume" else "credential"))

    private suspend fun add(granted: SharingAccount.Granted): Long = withContext(Dispatchers.IO) {
        val id = turn.withLock {
            database.addSharing(Sharing(granted.enrollment), account.site, granted.token.orEmpty()).also(syncs::remove)
        }
        SyncWorker.schedule(context)
        onChange()
        id
    }

    /** All of them, or one. False when it is worth trying again soon. */
    internal suspend fun sync(reason: SyncReason, only: Long? = null): Boolean = withContext(Dispatchers.IO) {
        var finished = true
        val ids = database.sharings().keys
        if (ids.isNotEmpty()) update(ids)
        for (id in ids) {
            if (only != null && id != only) continue
            syncing = id
            onChange()
            try {
                val failure = sync(id).sync(reason)?.failure as? ServerException
                if (failure?.problem in setOf(ServerException.Problem.UNREACHABLE, ServerException.Problem.BUSY)) finished = false
            } finally {
                syncing = null
                onChange()
            }
        }
        finished
    }

    /** What was paused, stopped or closed elsewhere counts here too, and the other way round. */
    private suspend fun update(ids: Set<Long>) {
        val session = sessions.session ?: return
        for (id in ids) sync(id).settle()
        val all = try {
            account.enrollments(session)
        } catch (_: ServerException) {
            return
        } catch (_: Account.Refused) {
            return
        } catch (_: Account.SignedOut) {
            // It ran out. What was agreed to goes on with its own credential.
            return
        }
        for (id in ids) sync(id).let { it.take(all.find { one -> one.id == it.sharing.enrollment.id }) }
    }

    suspend fun pause(id: Long) = change(id) { it.pause() }

    suspend fun resume(id: Long) = change(id) { it.resume(session()) }

    suspend fun moveHere(id: Long) = change(id) { it.moveHere(session()) }

    /** For good. [delete] also asks for what was sent to be deleted. */
    suspend fun stop(id: Long, delete: Boolean) = change(id) { it.stop(delete) }

    /** One that is over. */
    suspend fun remove(id: Long) = withContext(Dispatchers.IO) {
        database.removeSharing(id)
        syncs.remove(id)
        if (database.isUnused()) SyncWorker.cancel(context)
        onChange()
    }

    /** Before the session goes: nothing is sent for an account that isn't signed in. */
    suspend fun signOut() = withContext(Dispatchers.IO) {
        for (id in database.sharings().keys) sync(id).hold()
        onChange()
    }

    private fun session() = sessions.session ?: throw Account.SignedOut()

    private suspend fun change(id: Long, action: suspend (SharingSync) -> Unit) = withContext(Dispatchers.IO) {
        try {
            action(sync(id))
        } finally {
            onChange()
        }
    }

    internal fun states(): List<SharingState> = database.sharings().map { (id, sharing) -> SharingState(id, sharing, syncing == id) }

    /** What this phone can send. */
    val offered: Collection<RecordType> get() = HealthConnectSource.offered(context)
}

package com.pulshealth.sync

import android.content.Context
import android.os.Build
import androidx.health.connect.client.records.ExerciseRoute
import com.pulshealth.core.HttpRecordsServer
import com.pulshealth.core.RecordSource
import com.pulshealth.core.RecordType
import com.pulshealth.core.Sender
import com.pulshealth.core.ServerException
import com.pulshealth.core.SyncReason
import com.pulshealth.core.export.ExportSource
import com.pulshealth.core.member.Application
import com.pulshealth.core.member.HttpMemberClient
import com.pulshealth.core.member.Invitation
import com.pulshealth.core.member.InvitationLink
import com.pulshealth.core.member.Item
import com.pulshealth.core.member.MemberRefusal
import com.pulshealth.core.member.MemberStore
import com.pulshealth.core.member.MemberSync
import com.pulshealth.core.member.Membership
import java.util.TimeZone
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/** One connection to a business, as a screen shows it. */
data class MemberState(val id: Long, val membership: Membership, val waitingRoutes: List<String>, val syncing: Boolean)

/** An invitation, and what was sent for it when an earlier try got no answer. */
data class OpenInvitation(val link: InvitationLink, val invitation: Invitation, val earlier: Application?)

/** The businesses this phone sends to. Each has a sync of its own, beside the person's servers. */
class Memberships internal constructor(
    private val context: Context,
    private val database: SyncDatabase,
    private val source: RecordSource,
    private val values: () -> ExportSource,
    private val turn: Mutex,
    private val clientVersion: String,
    private val onChange: suspend () -> Unit,
) {
    private val syncs = ConcurrentHashMap<Long, MemberSync>()

    @Volatile internal var syncing: Long? = null

    private fun sync(id: Long): MemberSync = syncs.getOrPut(id) {
        val store = Store(id)
        MemberSync(
            store, HttpMemberClient(store.read().host), source, database.store(id), database.totals(id), database.aggregates(id),
            database.deviceID(),
            MemberSync.Facts(clientVersion, "Android ${Build.VERSION.RELEASE}"), values = values,
        ) { server, device ->
            HttpRecordsServer(server.url, server.token, server.user, Sender(device, clientVersion, TimeZone.getDefault().id))
        }
    }

    private inner class Store(private val id: Long) : MemberStore {
        override fun read() = database.member(id) ?: throw IllegalStateException("The connection is gone")
        override fun write(membership: Membership) = database.write(id, membership)
        override val memberToken get() = database.memberToken(id)
        override var serverToken: String?
            get() = database.serverToken(id)?.ifEmpty { null }
            set(value) = database.setServerToken(id, value.orEmpty())
        override fun forgetTokens() = database.forgetTokens(id)
    }

    /** Asks PulsHealth what an invitation says. Nothing about the person is sent. */
    suspend fun open(link: InvitationLink): OpenInvitation = withContext(Dispatchers.IO) {
        val earlier = database.application()?.takeIf { it.host == link.host && it.code == link.code }
        try {
            OpenInvitation(link, HttpMemberClient(link.host).invitation(link.code), earlier)
        } catch (e: MemberRefusal) {
            // A personal link works once. This may be the time its answer got lost.
            if (e.code != "used" || earlier == null) throw e
            OpenInvitation(link, earlier.invitation, earlier)
        }
    }

    /** Joins, and returns the new connection. [MemberRefusal] or [ServerException] say why not. */
    suspend fun join(application: Application): Long = withContext(Dispatchers.IO) {
        database.save(application)
        val client = HttpMemberClient(application.host)
        val joined = MemberSync.join(application, client, HealthConnectSource.offered(context), System.currentTimeMillis())
        val id = turn.withLock {
            database.addMember(joined.membership, joined.memberToken, joined.serverToken.orEmpty()).also(syncs::remove)
        }
        database.save(null)
        SyncWorker.schedule(context)
        onChange()
        id
    }

    /** All of them, or one. False when it is worth trying again soon. */
    internal suspend fun sync(reason: SyncReason, only: Long? = null): Boolean {
        var finished = true
        for (id in withContext(Dispatchers.IO) { database.members().keys }) {
            if (only != null && id != only) continue
            syncing = id
            onChange()
            try {
                val sync = withContext(Dispatchers.IO) { sync(id) }
                val report = sync.sync(reason)
                if (sync.hasLeft) forget(id)
                val failure = report?.failure as? ServerException
                if (failure?.problem in setOf(ServerException.Problem.UNREACHABLE, ServerException.Problem.BUSY)) finished = false
            } finally {
                syncing = null
                onChange()
            }
        }
        return finished
    }

    suspend fun pause(id: Long) = change(id) { it.pause() }

    suspend fun resume(id: Long, skipping: Boolean) = change(id) { it.resume(skipping) }

    suspend fun set(id: Long, item: Item, on: Boolean) = change(id) { it.set(item, on) }

    /** It is gone from the list at once, and from the phone when PulsHealth knows. */
    suspend fun leave(id: Long) = change(id) {
        it.leave()
        if (it.hasLeft) forget(id)
    }

    /** One that is over. */
    suspend fun remove(id: Long) = change(id) { forget(id) }

    /** One map, just allowed in Android's own screen. */
    suspend fun send(id: Long, recordID: String, route: ExerciseRoute) =
        change(id) { sync -> turn.withLock { sync.send(route.toRoute(recordID)) } }

    private suspend fun change(id: Long, action: suspend (MemberSync) -> Unit) = withContext(Dispatchers.IO) {
        try {
            action(sync(id))
        } finally {
            onChange()
        }
    }

    private suspend fun forget(id: Long) = withContext(Dispatchers.IO) {
        database.removeMember(id)
        syncs.remove(id)
        if (database.isUnused()) SyncWorker.cancel(context)
    }

    internal fun states(): List<MemberState> = database.members().filterValues { it.phase != Membership.Phase.LEFT }
        .map { (id, membership) -> MemberState(id, membership, database.waitingRoutes(id), syncing == id) }

    /** What this phone can send. */
    val offered: Collection<RecordType> get() = HealthConnectSource.offered(context)
}

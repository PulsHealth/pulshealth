package com.pulshealth.app.requests

import android.util.Patterns
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.core.RecordType
import com.pulshealth.core.ServerException
import com.pulshealth.core.member.Application
import com.pulshealth.core.member.Invitation
import com.pulshealth.core.member.InvitationLink
import com.pulshealth.core.member.Item
import com.pulshealth.core.member.MemberRefusal
import com.pulshealth.sync.HealthConnectSource
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/**
 * An invitation from a business, from opening it to joining. Reading it says
 * nothing about the person, and nothing else happens before the last Continue.
 */
class Joining(private val app: PulsHealthApp, private val link: InvitationLink) {
    enum class Step { INVITATION, CONSENT, SHARE, IDENTITY }

    /** Why something did not work: PulsHealth's own words for the person, or ours. */
    data class Problem(val text: String?, val otherwise: Int)

    val offered: Collection<RecordType> = HealthConnectSource.offered(app)
    var invitation by mutableStateOf<Invitation?>(null)
    var problem by mutableStateOf<Problem?>(null)
        private set
    var step by mutableStateOf(Step.INVITATION)
    var busy by mutableStateOf(false)
        private set

    /** The connection it led to. */
    var joined by mutableStateOf<Long?>(null)
        private set
    private var declined by mutableStateOf(emptySet<String>())
    val knownAs = TextFieldState()
    val email = TextFieldState()
    private var earlier: Application? = null
    private var job: Job? = null

    fun read() {
        problem = null
        invitation = null
        step = Step.INVITATION
        job = app.mainScope.launch {
            // Opened from outside, the app may not know its own connections yet.
            app.sync.refresh()
            val existing = app.sync.state.value.members.find {
                it.membership.host == link.host && it.membership.code == link.code && !it.membership.isOver
            }
            if (existing != null) {
                joined = existing.id
                return@launch
            }
            try {
                val open = app.sync.memberships.open(link)
                earlier = open.earlier?.also {
                    knownAs.edit { replace(0, length, it.knownAs) }
                    email.edit { replace(0, length, it.email.orEmpty()) }
                }
                declined = earlier?.let { before ->
                    open.invitation.collection.items.filter { it.optional && it.key !in before.selection }.mapTo(HashSet()) { it.key }
                } ?: emptySet()
                invitation = open.invitation
            } catch (e: Exception) {
                problem = explain(e, R.string.join_unreachable)
            }
        }
    }

    fun isAvailable(item: Item) = item.source(offered) != null

    /** The item's switch, or null for one that has none. */
    fun isOn(item: Item): Boolean? =
        if (item.optional && isAvailable(item) && !(item.isRoutes && item.type in declined)) item.key !in declined else null

    fun set(item: Item, on: Boolean) {
        declined = if (on) declined - item.key else declined + item.key
    }

    val selection: List<Item>
        get() = invitation?.collection?.items.orEmpty().filter {
            isAvailable(it) && it.key !in declined && !(it.isRoutes && it.type in declined)
        }

    /** What to ask Health Connect for before joining. */
    val types get() = selection.mapNotNullTo(LinkedHashSet()) { it.source(offered) }

    val isIdentified: Boolean
        get() {
            val invitation = invitation ?: return false
            return (invitation.wantsCode || !invitation.wantsName || knownAs.text.isNotBlank()) &&
                (!invitation.wantsCode || knownAs.text.isNotBlank()) &&
                (!invitation.wantsEmail || Patterns.EMAIL_ADDRESS.matcher(email.text.trim()).matches())
        }

    fun join() {
        val invitation = invitation ?: return
        busy = true
        problem = null
        job = app.mainScope.launch {
            val mail = email.text.trim().toString().takeIf { invitation.wantsEmail }
            val name = (if (invitation.wantsCode) invitation.code ?: knownAs.text else if (invitation.wantsName) knownAs.text else mail.orEmpty())
            val application = Application(
                id = earlier?.id ?: UUID.randomUUID().toString(), host = link.host, code = link.code,
                invitation = invitation, knownAs = name.trim().take(120).toString(), email = mail, selection = selection.map { it.key },
            )
            earlier = application
            try {
                val id = app.sync.memberships.join(application)
                joined = id
                app.scope.launch { app.sync.syncMember(id) }
            } catch (e: Exception) {
                if ((e as? MemberRefusal)?.code == "changed") {
                    // What was agreed to is no longer what is asked for.
                    read()
                    job?.join()
                    problem = Problem(null, R.string.join_changed)
                } else {
                    problem = explain(e, R.string.join_failed)
                }
            } finally {
                busy = false
            }
        }
    }

    fun close() {
        // Not while joining: its answer is what makes the connection.
        if (!busy) job?.cancel()
    }

    private fun explain(e: Exception, otherwise: Int): Problem = when (e) {
        is CancellationException -> throw e
        is MemberRefusal -> if (e.code == "already_joined") Problem(null, R.string.join_other) else Problem(e.message?.ifEmpty { null }, otherwise)
        is ServerException -> Problem(null, if (e.problem == ServerException.Problem.NEEDS_UPDATE) R.string.join_update else otherwise)
        else -> throw e
    }
}

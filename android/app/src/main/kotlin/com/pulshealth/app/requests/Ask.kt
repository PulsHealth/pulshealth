package com.pulshealth.app.requests

import androidx.annotation.StringRes
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.connections.PulsHealthServer
import com.pulshealth.app.connections.text
import com.pulshealth.app.export.ExportDraft
import com.pulshealth.app.types.label
import com.pulshealth.core.Account
import com.pulshealth.core.Asked
import com.pulshealth.core.FileRequest
import com.pulshealth.core.RecordType
import com.pulshealth.core.RequestLink
import com.pulshealth.core.ServerAddress
import com.pulshealth.core.ServerException
import com.pulshealth.core.SignIn
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.sync.Server
import com.pulshealth.sync.SessionStore
import com.pulshealth.sync.SyncController
import com.pulshealth.sync.SyncController.CanAsk
import java.net.URI
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

/** Where the data goes that someone is asked for. */
sealed interface Destination {
    data class Own(val server: Server) : Destination
    data object PulsHealth : Destination
    /** One time only: it goes where the other person sends it. */
    data object AFile : Destination
}

/** Asking someone for their data. It ends in a link, which is all there is of a request: the app keeps none. */
class Ask(private val app: PulsHealthApp) {
    /** One copy of certain days, instead of data that keeps coming. */
    var once by mutableStateOf(false)

    /** Through yesterday: a day's total exists once the day is over. */
    var draft by mutableStateOf(fresh())
        private set

    /** A route can show where someone lives, so nobody is asked for one by default. */
    var routes by mutableStateOf(false)
    var uploads by mutableStateOf(false)
    val address = TextFieldState()
    val name = TextFieldState()
    val message = TextFieldState()

    private var chosen by mutableStateOf<Destination?>(null)

    /** What each server last said, by its ID. */
    var answers by mutableStateOf(emptyMap<Long, CanAsk>())
        internal set

    var problem by mutableStateOf<String?>(null)
        private set
    var busy by mutableStateOf(false)
        private set
    var link by mutableStateOf<String?>(null)
        private set

    fun change(edit: ExportDraft) {
        draft = edit
        problem = null
    }

    fun choose(destination: Destination) {
        chosen = destination
        problem = null
    }

    /** What was chosen, if it still can, or else the first of the person's servers that can. */
    fun destination(servers: List<Server>): Destination? {
        fun can(server: Server) = answers[server.id] == CanAsk.YES
        when (val chosen = chosen) {
            Destination.AFile -> if (once) return chosen
            Destination.PulsHealth -> if (!once) return chosen
            is Destination.Own -> servers.find { it.id == chosen.server.id && can(it) }?.let { return Destination.Own(it) }
            null -> Unit
        }
        return own(servers).firstOrNull(::can)?.let(Destination::Own) ?: Destination.AFile.takeIf { once }
    }

    /** The PulsHealth server has a row of its own. */
    fun own(servers: List<Server>) = servers.filterNot { PulsHealthServer.runs(it.url) }

    /** A server may have been updated since, or not have been there. */
    suspend fun askServers(servers: List<Server>) {
        for (server in own(servers)) {
            if (answers[server.id] != CanAsk.YES || server.paused) answers = answers + (server.id to app.sync.canAsk(server))
        }
    }

    private fun values(): List<Asked> = draft.aggregates.flatMap { (type, amounts) ->
        amounts.flatMap { Asked.values(type, it.function, it.unit) }
    }

    private fun asked(): List<Asked> = draft.types.flatMap(Asked::records) + values()

    /** The names of what an iPhone doesn't have, among what is asked for. */
    fun onlyAndroid(): List<RecordType> = draft.types.filter { type -> Asked.records(type).all { it.onlyAndroid } } +
        draft.aggregates.filter { (type, amounts) -> type !in draft.types && amounts.all { a -> Asked.values(type, a.function, a.unit).all { it.onlyAndroid } } }.keys

    /** Why [to] can't take what was chosen, or the days can't hold it. */
    fun misfit(to: Destination?): String? {
        val units = draft.aggregates.values.flatten().map { it.unit }
        val end = draft.lastDay.plusDays(1)
        return when {
            once && AggregateUnit.MONTH in units && firstMonth(draft.firstDay).plusMonths(1) > end -> app.getString(R.string.ask_need_month)
            once && AggregateUnit.WEEK in units && firstWeek(draft.firstDay).plusWeeks(1) > end -> app.getString(R.string.ask_need_week)
            to == Destination.PulsHealth -> {
                val refused = (draft.types + draft.aggregates.keys).firstOrNull { type ->
                    val asked = (if (type in draft.types) Asked.records(type) else emptyList()) +
                        draft.aggregates[type].orEmpty().flatMap { Asked.values(type, it.function, it.unit) }
                    asked.any { !Account.takes(it) }
                }
                when {
                    refused != null -> app.getString(R.string.ask_server_refuses, app.getString(refused.label))
                    asked().size > Account.MOST -> app.getString(R.string.ask_too_much_server)
                    else -> null
                }
            }
            to == Destination.AFile && asked().count { !it.onlyAndroid } > FileRequest.MOST -> app.getString(R.string.ask_too_much_file)
            else -> null
        }
    }

    // Weeks and months are the calendar's, and only whole ones are sent.
    private fun firstWeek(day: LocalDate) = day.plusDays((8L - day.dayOfWeek.value) % 7)
    private fun firstMonth(day: LocalDate) = if (day.dayOfMonth == 1) day else day.withDayOfMonth(1).plusMonths(1)

    /** [signIn] is called when the PulsHealth server needs to know first who asks. */
    fun create(to: Destination, signIn: () -> Unit) {
        if (busy) return
        problem = null
        val session = if (to == Destination.PulsHealth) app.account.session else null
        if (to == Destination.PulsHealth && session == null) return signIn()
        busy = true
        app.mainScope.launch {
            try {
                link = when (to) {
                    Destination.AFile -> file()
                    Destination.PulsHealth -> app.account.server.request(
                        session!!, asked(), name.text.toString(), message.text.toString(),
                        LocalDate.now().atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli(),
                    )
                    is Destination.Own -> toServer(to.server)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Account.SignedOut) {
                app.account.session = null
                signIn()
            } catch (e: Account.Refused) {
                problem = e.reason ?: app.getString(R.string.ask_failed)
            } catch (_: ServerException) {
                problem = app.getString(R.string.problem_unreachable)
            } finally {
                busy = false
            }
        }
    }

    fun failed(@StringRes why: Int) {
        problem = app.getString(why)
    }

    private fun file(): String? {
        var to: String? = null
        if (uploads) {
            to = (ServerAddress.validate(address.text.toString(), localHttp = false) as? ServerAddress.Result.Valid)?.url
            if (to == null || !FileRequest.takesFiles(to)) {
                failed(R.string.ask_address_bad)
                return null
            }
        }
        val link = FileRequest.link(
            asked(), draft.firstDay, draft.lastDay, draft.format, to, name.text.toString(), message.text.toString(),
        )
        if (link == null) failed(R.string.ask_too_much_file)
        return link
    }

    /** The server makes a user and a token for whoever opens the link, so this phone's own never leaves it. */
    private suspend fun toServer(server: Server): String? = when (val made = app.sync.invite(server)) {
        is SyncController.Invitation.Failed -> null.also { failed(made.problem.text) }
        is SyncController.Invitation.Made -> {
            val link = RequestLink(made.code, draft.types, values(), routes, name.text.toString(), message.text.toString())
            if (once) link.once(draft.firstDay, draft.lastDay) else link.setup()
        }
    }

    /** After the link was handed over. The next request starts empty, but for the name. */
    fun done() {
        link = null
        draft = fresh()
        routes = false
        message.clearText()
    }

    private fun fresh() = ExportDraft(firstDay = LocalDate.now().minusDays(30), lastDay = LocalDate.now().minusDays(1))

    companion object {
        /** The host of a server that only works at home, or null. */
        fun localHost(server: Server): String? = URI(server.url).host?.takeIf(ServerAddress::isLocalNetworkHost)
    }
}

/** The PulsHealth account on this phone, for what is done in the app itself. */
class SignedIn(private val store: SessionStore) {
    val server = Account(PulsHealthServer.SITE)
    private var known by mutableStateOf(store.session)

    var session: String?
        get() = known
        set(value) {
            store.session = value
            known = value
        }

    private var attempt: SignIn? = null

    /** The page to open in the browser. */
    fun start(): String = SignIn().also { attempt = it }.page(PulsHealthServer.SITE)

    /** What the browser came back with. False when it is not the answer to [start]. */
    suspend fun finish(callback: String): Boolean {
        val signIn = attempt ?: return false
        val code = signIn.code(callback) ?: return false
        attempt = null
        return try {
            session = server.session(signIn, code)
            true
        } catch (_: Account.Refused) {
            false
        } catch (_: ServerException) {
            false
        }
    }

    /** Gone from the phone at once, also when the server can't be told. */
    suspend fun signOut() {
        val old = session ?: return
        session = null
        try {
            server.signOut(old)
        } catch (_: ServerException) {
            // It ends by itself.
        }
    }
}

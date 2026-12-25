package com.pulshealth.app.connections

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.navigation.NavBackStackEntry
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.NavType
import androidx.navigation.compose.composable
import androidx.navigation.navArgument
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.Tab
import com.pulshealth.app.requests.FileAnswerScreen
import com.pulshealth.app.requests.JOIN
import com.pulshealth.app.requests.JoinScreen
import com.pulshealth.app.requests.MEMBER
import com.pulshealth.app.requests.MemberScreen
import com.pulshealth.app.requests.ask
import com.pulshealth.app.requests.back
import com.pulshealth.app.requests.headline
import com.pulshealth.app.types.label
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.MainButton
import com.pulshealth.app.ui.Screen
import com.pulshealth.sync.SentCopy
import com.pulshealth.sync.Server
import com.pulshealth.sync.ServerState
import com.pulshealth.sync.SyncState
import java.net.URI
import kotlinx.coroutines.launch

const val YOUR_SERVER = "connections/your-server"
const val PULSHEALTH_SERVER = "connections/pulshealth-server"

/** A setup or one-time link, held by [ConnectForm.review]. */
const val REQUEST = "connections/request"

/** A request for a file, held by [ConnectForm.fileAnswer]. */
const val FILE_REQUEST = "connections/file-request"

private const val ASK = "connections/ask"
private const val ADD = "connections/add"
const val SHARE = "connections/share"

private const val SERVER = "connections/server/{id}"
private const val SAMPLES = "connections/server/{id}/raw-samples"
private const val ACTIVITY = "connections/server/{id}/activity"

private fun String.of(id: Long) = replace("{id}", "$id")

/** The pages of the Connections tab. Every route starts with `connections/`. */
fun NavGraphBuilder.connections(app: PulsHealthApp, nav: NavHostController, form: ConnectForm) {
    composable(Tab.CONNECTIONS.home) {
        val state by app.sync.state.collectAsState()
        if (state.loaded) {
            ConnectionsScreen(state, { nav.navigate(SERVER.of(it.id)) }, onAdd = { nav.navigate(ADD) }, onForget = { app.scope.launch { app.sync.forget(it) } }, onMember = { nav.navigate(MEMBER.of(it)) })
        }
    }
    val connected = { id: Long -> nav.navigate(SERVER.of(id)) { popUpTo(Tab.CONNECTIONS.home) } }
    composable(ADD) {
        Screen(stringResource(R.string.connections_add_title), onBack = nav::popBackStack) {
            Group {
                Item(stringResource(R.string.connect_title), onClick = { form.forgetError(); nav.navigate(YOUR_SERVER) })
                Line()
                Item(stringResource(R.string.pulshealth_server), onClick = { form.forgetError(); nav.navigate(PULSHEALTH_SERVER) })
                Line()
                Item(stringResource(R.string.share_title), onClick = { form.forgetError(); nav.navigate(SHARE) })
            }
        }
    }
    composable(YOUR_SERVER) {
        ConnectScreen(app, form, onBack = nav::popBackStack, onLink = nav::navigate, onConnected = connected)
    }
    composable(PULSHEALTH_SERVER) {
        PulsHealthServerScreen(
            app, form, onBack = nav::popBackStack, onOther = { nav.navigate(YOUR_SERVER) }, onConnected = connected,
        )
    }
    composable(SHARE) {
        val clipboard = rememberClipboardText()
        Screen(stringResource(R.string.share_title), onBack = nav::popBackStack) {
            MainButton(stringResource(R.string.share_paste), { form.open(app, clipboard())?.let(nav::navigate) })
            form.error?.let { Text(stringResource(it), color = MaterialTheme.colorScheme.error) }
            Group { Item(stringResource(R.string.ask_title), onClick = { nav.navigate(ASK) }) }
        }
    }
    ask(app, nav, ASK, onServer = { form.forgetError(); nav.navigate(YOUR_SERVER) })
    composable(FILE_REQUEST) {
        val answer = form.fileAnswer
        if (answer != null) {
            val close = {
                answer.close()
                nav.popBackStack(Tab.CONNECTIONS.home, inclusive = false)
                form.fileAnswer = null
            }
            BackHandler { close() }
            FileAnswerScreen(answer) { close() }
        } else {
            LaunchedEffect(Unit) { nav.popBackStack(Tab.CONNECTIONS.home, inclusive = false) }
        }
    }
    composable(JOIN) {
        val joining = form.joining
        if (joining != null) {
            val close = {
                joining.close()
                nav.popBackStack(Tab.CONNECTIONS.home, inclusive = false)
                form.joining = null
            }
            BackHandler { if (!joining.busy) joining.back(close) }
            JoinScreen(app, joining, onClose = close, onJoined = {
                nav.navigate(MEMBER.of(it)) { popUpTo(Tab.CONNECTIONS.home) }
                form.joining = null
            })
        } else {
            LaunchedEffect(Unit) { nav.popBackStack(Tab.CONNECTIONS.home, inclusive = false) }
        }
    }
    composable(MEMBER, listOf(navArgument("id") { type = NavType.LongType })) { entry ->
        val state by app.sync.state.collectAsState()
        val member = state.members.find { it.id == entry.arguments?.getLong("id") }
        if (member != null) MemberScreen(app, state, member, onBack = nav::popBackStack)
        else if (state.loaded) LaunchedEffect(Unit) { nav.popBackStack(Tab.CONNECTIONS.home, inclusive = false) }
    }
    composable(REQUEST) {
        val state by app.sync.state.collectAsState()
        val review = form.review
        if (review != null) {
            val close = {
                review.stop()
                nav.popBackStack(Tab.CONNECTIONS.home, inclusive = false)
                form.review = null
            }
            BackHandler { close() }
            ReviewScreen(app, state, review, onClose = close, onConnected = {
                connected(it)
                form.review = null
            })
        } else {
            // Android ended the app meanwhile. A link is never written down, so it is gone.
            LaunchedEffect(Unit) { nav.popBackStack(Tab.CONNECTIONS.home, inclusive = false) }
        }
    }
    server(app, nav, SERVER) { state, server ->
        ServerScreen(
            app, state, server, onBack = nav::popBackStack,
            onSamples = { nav.navigate(SAMPLES.of(server.server.id)) },
            onActivity = { nav.navigate(ACTIVITY.of(server.server.id)) },
        )
    }
    server(app, nav, SAMPLES) { _, server -> SamplesScreen(app, server, onBack = nav::popBackStack) }
    server(app, nav, ACTIVITY) { _, server -> ActivityScreen(server, onBack = nav::popBackStack) }
}

/** A page about one server, which closes when the server is gone. */
private fun NavGraphBuilder.server(
    app: PulsHealthApp,
    nav: NavHostController,
    route: String,
    page: @Composable (SyncState, ServerState) -> Unit,
) = composable(route, listOf(navArgument("id") { type = NavType.LongType })) { entry: NavBackStackEntry ->
    val state by app.sync.state.collectAsState()
    val id = entry.arguments?.getLong("id")
    val server = state.servers.find { it.server.id == id }
    if (server != null) page(state, server)
    else if (state.loaded) LaunchedEffect(Unit) { nav.popBackStack(Tab.CONNECTIONS.home, inclusive = false) }
}

val Server.title: String get() = name ?: URI(url).host

@Composable
internal fun ConnectionsScreen(
    state: SyncState,
    onServer: (Server) -> Unit,
    onAdd: () -> Unit,
    onForget: (SentCopy) -> Unit,
    onMember: (Long) -> Unit = {},
) {
    var opened by rememberSaveable { mutableStateOf<Long?>(null) }
    Screen(
        stringResource(R.string.tab_connections),
        actions = {
            if (state.servers.isNotEmpty() || state.members.isNotEmpty()) {
                IconButton(onAdd) { Icon(painterResource(R.drawable.ic_add), stringResource(R.string.connections_add)) }
            }
        },
    ) {
        if (state.servers.isEmpty() && state.members.isEmpty()) {
            Text(stringResource(R.string.connections_none), style = MaterialTheme.typography.titleLarge)
            MainButton(stringResource(R.string.connections_add), onAdd)
        }
        if (state.servers.isNotEmpty()) {
            Group {
                state.servers.forEachIndexed { index, it ->
                    if (index > 0) Line()
                    Item(it.server.title, value = headline(state, it), onClick = { onServer(it.server) })
                }
            }
        }
        if (state.members.isNotEmpty()) {
            Group(stringResource(R.string.member_businesses)) {
                state.members.forEachIndexed { index, member ->
                    if (index > 0) Line()
                    Item(member.membership.business, value = headline(member), onClick = { onMember(member.id) })
                }
            }
        }
        if (state.copies.isNotEmpty()) {
            Group(stringResource(R.string.copies)) {
                state.copies.forEachIndexed { index, copy ->
                    if (index > 0) Line()
                    Item(URI(copy.url).host, value = day(copy.time), onClick = { opened = copy.id })
                }
            }
        }
    }
    state.copies.find { it.id == opened }?.let { copy ->
        CopyDialog(copy, onClose = { opened = null }, onForget = { opened = null; onForget(copy) })
    }
}

@Composable
private fun CopyDialog(copy: SentCopy, onClose: () -> Unit, onForget: () -> Unit) = AlertDialog(
    onDismissRequest = onClose,
    title = { Text(URI(copy.url).host) },
    text = {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(copy.types.map { stringResource(it.label) }.joinToString(", "))
            Text("${day(copy.period.first)} – ${day(copy.period.last)}")
            Text(stringResource(R.string.copy_stays), color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    },
    confirmButton = { TextButton(onClose) { Text(stringResource(R.string.done)) } },
    dismissButton = { TextButton(onForget) { Text(stringResource(R.string.copy_forget)) } },
)

package com.pulshealth.app.connections

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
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
import com.pulshealth.app.types.TypeIcon
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.MainButton
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.RecordType
import com.pulshealth.sync.Server
import com.pulshealth.sync.ServerState
import com.pulshealth.sync.SyncState
import java.net.URI
import kotlinx.coroutines.launch

const val YOUR_SERVER = "connections/your-server"
const val PULSHEALTH_SERVER = "connections/pulshealth-server"

/** A setup or one-time link, held by [ConnectForm.review]. */
const val REQUEST = "connections/request"

private const val ADD = "connections/add"
private const val SHARE = "connections/share"
private const val SCAN = "connections/scan"

private const val SERVER = "connections/server/{id}"
private const val SAMPLES = "connections/server/{id}/raw-samples"
private const val AGGREGATES = "connections/server/{id}/aggregates"
private const val ACTIVITY = "connections/server/{id}/activity"
private const val SERVER_SETTINGS = "connections/server/{id}/settings"
private const val TYPE = "connections/server/{id}/type/{type}"
private const val HISTORY = "connections/history"

private fun String.of(id: Long) = replace("{id}", "$id")

/** The page of one server. */
fun serverPage(id: Long) = SERVER.of(id)

/** The pages of the Connections tab. Every route starts with `connections/`. */
fun NavGraphBuilder.connections(app: PulsHealthApp, nav: NavHostController, form: ConnectForm) {
    composable(Tab.CONNECTIONS.home) {
        val state by app.sync.state.collectAsState()
        if (state.loaded) {
            ConnectionsScreen(state, { nav.navigate(SERVER.of(it.id)) }, onAdd = { nav.navigate(ADD) }, onHistory = { nav.navigate(HISTORY) })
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
        ConnectScreen(app, form, onBack = nav::popBackStack, onScan = { nav.navigate(SCAN) }, onLink = nav::navigate, onConnected = connected)
    }
    composable(PULSHEALTH_SERVER) {
        PulsHealthServerScreen(
            app, form, onBack = nav::popBackStack, onOther = { nav.navigate(YOUR_SERVER) }, onConnected = connected,
        )
    }
    composable(SHARE) {
        val clipboard = rememberClipboardText()
        Screen(stringResource(R.string.share_title), onBack = nav::popBackStack) {
            if (LocalContext.current.hasCamera()) {
                MainButton(stringResource(R.string.scan_button), { nav.navigate(SCAN) }, icon = R.drawable.ic_qr_code_scanner)
            }
            FilledTonalButton(
                { form.open(app, clipboard())?.let(nav::navigate) },
                Modifier.fillMaxWidth().heightIn(min = 52.dp),
            ) { Text(stringResource(R.string.share_paste)) }
            form.error?.let { Text(stringResource(it), color = MaterialTheme.colorScheme.error) }
        }
    }
    composable(SCAN) {
        ScanScreen(app, form, onBack = nav::popBackStack) { page ->
            // Back from what a code opened is the page before the camera.
            nav.popBackStack()
            nav.navigate(page) { launchSingleTop = true }
        }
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
    server(app, nav, SERVER) { state, server, _ ->
        ServerScreen(
            app, state, server, onBack = nav::popBackStack,
            onSamples = { nav.navigate(SAMPLES.of(server.server.id)) },
            onAggregates = { nav.navigate(AGGREGATES.of(server.server.id)) },
            onActivity = { nav.navigate(ACTIVITY.of(server.server.id)) },
            onSettings = { nav.navigate(SERVER_SETTINGS.of(server.server.id)) },
            onType = { nav.navigate(TYPE.of(server.server.id).replace("{type}", it.wire)) },
        )
    }
    server(app, nav, SERVER_SETTINGS) { _, server, _ ->
        ServerSettingsScreen(app, server, onBack = nav::popBackStack, onEdit = { form.edit(server.server); nav.navigate(YOUR_SERVER) })
    }
    server(app, nav, TYPE) { state, server, type ->
        RecordType.entries.find { it.wire == type }?.let { TypeSyncScreen(app, state, server, it, onBack = nav::popBackStack) }
    }
    composable(HISTORY) {
        val state by app.sync.state.collectAsState()
        HistoryScreen(state.copies, onBack = nav::popBackStack) { app.scope.launch { app.sync.forget(it) } }
    }
    server(app, nav, SAMPLES) { _, server, _ -> SamplesScreen(app, server, onBack = nav::popBackStack) }
    server(app, nav, AGGREGATES) { state, server, _ -> ServerAggregatesScreen(app, state, server, onBack = nav::popBackStack) }
    server(app, nav, ACTIVITY) { _, server, _ ->
        val runs by produceState(server.runs, server.runs) { value = app.sync.runs(server.server.id) }
        ActivityScreen(server, runs, onBack = nav::popBackStack)
    }
}

/** A page about one server, which closes when the server is gone. */
private fun NavGraphBuilder.server(
    app: PulsHealthApp,
    nav: NavHostController,
    route: String,
    page: @Composable (SyncState, ServerState, type: String?) -> Unit,
) = composable(route, listOf(navArgument("id") { type = NavType.LongType })) { entry: NavBackStackEntry ->
    val state by app.sync.state.collectAsState()
    val id = entry.arguments?.getLong("id")
    val server = state.servers.find { it.server.id == id }
    if (server != null) page(state, server, entry.arguments?.getString("type"))
    else if (state.loaded) LaunchedEffect(Unit) { nav.popBackStack(Tab.CONNECTIONS.home, inclusive = false) }
}

val Server.title: String get() = name ?: URI(url).host

@Composable
internal fun ConnectionsScreen(
    state: SyncState,
    onServer: (Server) -> Unit,
    onAdd: () -> Unit,
    onHistory: () -> Unit,
) {
    Screen(
        stringResource(R.string.tab_connections),
        actions = {
            if (state.servers.isNotEmpty()) {
                IconButton(onAdd) { Icon(painterResource(R.drawable.ic_add), stringResource(R.string.connections_add)) }
            }
        },
    ) {
        if (state.servers.isEmpty()) {
            Text(stringResource(R.string.connections_none), style = MaterialTheme.typography.titleLarge)
            MainButton(stringResource(R.string.connections_add), onAdd)
        } else {
            Group {
                state.servers.forEachIndexed { index, it ->
                    if (index > 0) Line()
                    Item(
                        it.server.title,
                        detail = listOfNotNull(headline(state, it), it.syncedAt?.let(::ago)).joinToString(" · "),
                        onClick = { onServer(it.server) },
                        leading = { TypeIcon(R.drawable.ic_storage, MaterialTheme.colorScheme.primary) },
                    )
                }
            }
        }
        // Quiet, and only once there is something behind it.
        if (state.copies.isNotEmpty()) {
            TextButton(onHistory, Modifier.fillMaxWidth()) { Text(stringResource(R.string.connection_history)) }
        }
    }
}

package com.pulshealth.app.connections

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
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
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.Screen
import com.pulshealth.sync.Server
import com.pulshealth.sync.ServerState
import com.pulshealth.sync.SyncState
import java.net.URI

const val YOUR_SERVER = "connections/your-server"

private const val SERVER = "connections/server/{id}"
private const val SAMPLES = "connections/server/{id}/raw-samples"
private const val ACTIVITY = "connections/server/{id}/activity"

private fun String.of(id: Long) = replace("{id}", "$id")

/** The pages of the Connections tab. Every route starts with `connections/`. */
fun NavGraphBuilder.connections(app: PulsHealthApp, nav: NavHostController, form: ConnectForm) {
    composable(Tab.CONNECTIONS.home) {
        val state by app.sync.state.collectAsState()
        if (state.loaded) {
            ConnectionsScreen(state, { nav.navigate(SERVER.of(it.id)) }, onAdd = { nav.navigate(YOUR_SERVER) })
        }
    }
    composable(YOUR_SERVER) {
        ConnectScreen(app, form, onBack = nav::popBackStack, onConnected = {
            nav.navigate(SERVER.of(it)) { popUpTo(Tab.CONNECTIONS.home) }
        })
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
private fun ConnectionsScreen(state: SyncState, onServer: (Server) -> Unit, onAdd: () -> Unit) = Screen(
    stringResource(R.string.tab_connections),
    actions = {
        if (state.servers.isNotEmpty()) {
            IconButton(onAdd) { Icon(painterResource(R.drawable.ic_add), stringResource(R.string.connections_add)) }
        }
    },
) {
    if (state.servers.isEmpty()) {
        Text(stringResource(R.string.connections_none), style = MaterialTheme.typography.titleLarge)
        Button(onAdd, Modifier.fillMaxWidth().heightIn(min = 52.dp)) { Text(stringResource(R.string.connections_add)) }
    } else {
        Group {
            state.servers.forEachIndexed { index, it ->
                if (index > 0) Line()
                Item(it.server.title, value = headline(state, it), onClick = { onServer(it.server) })
            }
        }
    }
}

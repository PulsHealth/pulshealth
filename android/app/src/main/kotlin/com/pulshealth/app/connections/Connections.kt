package com.pulshealth.app.connections

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.Tab
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Screen
import com.pulshealth.sync.SyncState
import java.net.URI

const val YOUR_SERVER = "connections/your-server"
private const val SERVER = "connections/server"

/** The pages of the Connections tab. Every route starts with `connections/`. */
fun NavGraphBuilder.connections(app: PulsHealthApp, nav: NavHostController, form: ConnectForm) {
    composable(Tab.CONNECTIONS.home) {
        val state by app.sync.state.collectAsState()
        if (state.loaded) ConnectionsScreen(state, onServer = { nav.navigate(SERVER) }, onAdd = { nav.navigate(YOUR_SERVER) })
    }
    composable(YOUR_SERVER) {
        ConnectScreen(app, form, onBack = nav::popBackStack, onConnected = {
            nav.navigate(SERVER) { popUpTo(Tab.CONNECTIONS.home) }
        })
    }
    composable(SERVER) {
        val state by app.sync.state.collectAsState()
        if (state.server != null) ServerScreen(app, state, onBack = nav::popBackStack)
        else if (state.loaded) LaunchedEffect(Unit) { nav.popBackStack(Tab.CONNECTIONS.home, inclusive = false) }
    }
}

@Composable
private fun ConnectionsScreen(state: SyncState, onServer: () -> Unit, onAdd: () -> Unit) =
    Screen(stringResource(R.string.tab_connections)) {
        val server = state.server
        if (server != null) {
            Group { Item(URI(server.url).host, value = state.headline(), onClick = onServer) }
        } else {
            Text(stringResource(R.string.connections_none), style = MaterialTheme.typography.titleLarge)
            Button(onAdd, Modifier.fillMaxWidth().heightIn(min = 52.dp)) { Text(stringResource(R.string.connections_add)) }
        }
    }

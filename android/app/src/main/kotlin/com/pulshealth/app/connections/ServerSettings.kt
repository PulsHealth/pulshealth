package com.pulshealth.app.connections

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.access.openHealthSettings
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.Screen
import com.pulshealth.sync.ServerState
import com.pulshealth.sync.SyncProblem
import androidx.compose.ui.platform.LocalContext
import kotlinx.coroutines.launch

private sealed interface Test {
    data object Running : Test
    data class Done(val problem: SyncProblem?) : Test
}

/** Where a server is and as whom, whether it answers, and sending everything again. */
@Composable
internal fun ServerSettingsScreen(app: PulsHealthApp, server: ServerState, onBack: () -> Unit, onEdit: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var test by remember { mutableStateOf<Test?>(null) }
    var asks by rememberSaveable { mutableStateOf(false) }
    val id = server.server.id
    Screen(stringResource(R.string.connection_settings), onBack) {
        Group {
            SelectionContainer {
                Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Fact(R.string.connect_address, server.server.url)
                    Fact(R.string.connect_user, server.server.userID)
                }
            }
            Line()
            Item(stringResource(R.string.edit_connection), onClick = onEdit)
            Line()
            Item(
                stringResource(R.string.test_connection),
                detail = when (val now = test) {
                    null -> null
                    Test.Running -> stringResource(R.string.test_running)
                    is Test.Done -> stringResource(now.problem?.text ?: R.string.test_works)
                },
                onClick = {
                    if (test != Test.Running) {
                        test = Test.Running
                        scope.launch { test = Test.Done(app.sync.test(id)) }
                    }
                },
            )
        }
        Group { Item(stringResource(R.string.health_access), onClick = { context.openHealthSettings() }) }
        SendAgainButton(!server.server.paused && !server.syncing && server.server.types.isNotEmpty()) { asks = true }
    }
    if (asks) {
        SendAgainDialog(stringResource(R.string.send_again_all), onClose = { asks = false }) {
            app.scope.launch { app.sync.sendAgain(id) }
        }
    }
}

@Composable
private fun Fact(label: Int, value: String) = Column {
    Text(stringResource(label), style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    Text(value, style = MaterialTheme.typography.bodyLarge)
}

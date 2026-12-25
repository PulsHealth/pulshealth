package com.pulshealth.app.connections

import android.content.Intent
import android.health.connect.HealthConnectManager
import android.text.format.DateUtils
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.contracts.ExerciseRouteRequestContract
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.types.label
import com.pulshealth.app.types.rememberOfferedTypes
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.SyncReason
import com.pulshealth.sync.HealthConnectSource
import com.pulshealth.sync.RunEntry
import com.pulshealth.sync.SyncProblem
import com.pulshealth.sync.SyncState
import java.net.URI
import java.text.NumberFormat
import kotlinx.coroutines.launch

@Composable
fun ServerScreen(app: PulsHealthApp, state: SyncState, onBack: () -> Unit) {
    val context = LocalContext.current
    val types = rememberOfferedTypes()
    val missing = types.filter { it.wire !in state.access.types }

    fun sync() {
        app.scope.launch { app.sync.sync(SyncReason.MANUAL) }
    }

    var askedAt by rememberSaveable { mutableLongStateOf(0) }
    val permissions = rememberLauncherForActivityResult(PermissionController.createRequestPermissionResultContract()) {
        // Refused twice, Android no longer shows its screen and answers at
        // once; its settings are then the only way left.
        if (System.currentTimeMillis() - askedAt < 1_000) {
            context.startActivity(
                Intent(HealthConnectManager.ACTION_MANAGE_HEALTH_PERMISSIONS)
                    .putExtra(Intent.EXTRA_PACKAGE_NAME, context.packageName),
            )
        } else {
            sync()
        }
    }
    val allow = {
        askedAt = System.currentTimeMillis()
        permissions.launch(HealthConnectSource.permissions(types.toSet()))
    }

    var askedRoute by rememberSaveable { mutableStateOf<String?>(null) }
    val route = rememberLauncherForActivityResult(ExerciseRouteRequestContract()) { path ->
        askedRoute?.let { id ->
            app.scope.launch {
                app.sync.send(id, path)
                // "Always allow" opens all the others at once.
                if (path != null) app.sync.sync(SyncReason.FOREGROUND)
            }
        }
    }

    Screen(URI(state.server?.url.orEmpty()).host.orEmpty(), onBack, actions = { Menu(app) }) {
        Status(state, onSync = ::sync, onAllow = if (missing.size == types.size) allow else null)

        Group(stringResource(R.string.data)) {
            types.forEachIndexed { index, type ->
                if (index > 0) Line()
                val sent = state.progress[type]?.recordsSent ?: 0
                val name = stringResource(type.label)
                if (type in missing) {
                    Item(name, value = stringResource(R.string.no_access), trailing = if (missing.size == 1) allowButton(allow) else null)
                } else {
                    val count = NumberFormat.getIntegerInstance().format(sent)
                    Item(name, value = pluralStringResource(R.plurals.sent, sent.toInt(), count))
                }
            }
        }

        val waiting = state.waitingRoutes
        if (missing.size < types.size &&
            (!state.access.background || !state.access.history || waiting.isNotEmpty())
        ) {
            Group(stringResource(R.string.access)) {
                if (!state.access.background) Item(stringResource(R.string.access_background), trailing = allowButton(allow))
                if (!state.access.history) Item(stringResource(R.string.access_history), trailing = allowButton(allow))
                if (waiting.isNotEmpty()) {
                    Item(
                        stringResource(R.string.access_maps),
                        value = pluralStringResource(R.plurals.maps_waiting, waiting.size, waiting.size),
                        trailing = allowButton {
                            askedRoute = waiting.first()
                            route.launch(waiting.first())
                        },
                    )
                }
            }
        }

        if (state.runs.isNotEmpty()) {
            Group(stringResource(R.string.activity)) {
                state.runs.take(10).forEachIndexed { index, run ->
                    if (index > 0) Line()
                    Item(reason(run), value = "${result(run)} · ${ago(run.time)}")
                }
            }
        }
    }
}

@Composable
private fun Status(state: SyncState, onSync: () -> Unit, onAllow: (() -> Unit)?) = Group {
    val last = state.runs.firstOrNull()
    val noAccess = onAllow != null
    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        val failed = !state.syncing && !noAccess && state.problem != null
        Text(
            state.headline(noAccess),
            style = MaterialTheme.typography.titleLarge,
            color = if (failed) MaterialTheme.colorScheme.error else Color.Unspecified,
        )
        if (last != null && !state.syncing) {
            Text(stringResource(R.string.last_sync, ago(last.time)), color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (state.syncing) LinearProgressIndicator(Modifier.fillMaxWidth().padding(vertical = 8.dp))
        Button(
            onAllow ?: onSync,
            Modifier.fillMaxWidth().padding(top = 12.dp).heightIn(min = 52.dp),
            enabled = state.healthConnect && !state.syncing,
        ) { Text(stringResource(if (noAccess) R.string.allow_health else R.string.sync_now)) }
    }
}

private val SyncState.problem get() = SyncProblem.entries.find { it.name == runs.firstOrNull()?.problem }

@Composable
fun SyncState.headline(noAccess: Boolean = access.types.isEmpty()): String = stringResource(
    when {
        !healthConnect -> R.string.health_connect_missing
        syncing -> R.string.status_syncing
        noAccess || runs.isEmpty() -> R.string.status_ready
        else -> problem?.text ?: R.string.status_current
    },
)

private fun allowButton(onAllow: () -> Unit): @Composable () -> Unit = {
    TextButton(onAllow) { Text(stringResource(R.string.allow)) }
}

@Composable
private fun Menu(app: PulsHealthApp) {
    var open by remember { mutableStateOf(false) }
    var asks by rememberSaveable { mutableStateOf(false) }
    IconButton({ open = true }) { Icon(painterResource(R.drawable.ic_more), stringResource(R.string.more)) }
    DropdownMenu(open, { open = false }) {
        DropdownMenuItem({ Text(stringResource(R.string.disconnect)) }, { open = false; asks = true })
    }
    if (asks) {
        AlertDialog(
            onDismissRequest = { asks = false },
            title = { Text(stringResource(R.string.disconnect_title)) },
            text = { Text(stringResource(R.string.disconnect_text)) },
            confirmButton = {
                TextButton({ asks = false; app.scope.launch { app.sync.disconnect() } }) {
                    Text(stringResource(R.string.disconnect), color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton({ asks = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

private fun ago(time: Long): String =
    DateUtils.getRelativeTimeSpanString(time, maxOf(time, System.currentTimeMillis()), DateUtils.MINUTE_IN_MILLIS)
        .toString()

@Composable
private fun reason(run: RunEntry) = stringResource(
    when (run.reason) {
        SyncReason.FOREGROUND.wire -> R.string.run_foreground
        SyncReason.PERIODIC.wire -> R.string.run_periodic
        else -> R.string.run_manual
    },
)

@Composable
private fun result(run: RunEntry): String {
    SyncProblem.entries.find { it.name == run.problem }?.let { return stringResource(it.text) }
    val parts = buildList {
        if (run.sent > 0) add(pluralStringResource(R.plurals.run_sent, run.sent, run.sent))
        if (run.deleted > 0) add(pluralStringResource(R.plurals.run_deleted, run.deleted, run.deleted))
        if (run.maps > 0) add(pluralStringResource(R.plurals.run_maps, run.maps, run.maps))
    }
    return parts.joinToString(", ").ifEmpty { stringResource(R.string.run_nothing) }
}

val SyncProblem.text: Int
    get() = when (this) {
        SyncProblem.UNREACHABLE -> R.string.problem_unreachable
        SyncProblem.NOT_TRUSTED -> R.string.problem_not_trusted
        SyncProblem.WRONG_TOKEN -> R.string.problem_token
        SyncProblem.WRONG_USER -> R.string.problem_user
        SyncProblem.NEEDS_UPDATE -> R.string.problem_needs_update
        SyncProblem.REFUSED, SyncProblem.SOME_REJECTED -> R.string.problem_refused
        SyncProblem.BUSY -> R.string.problem_busy
        SyncProblem.TOKEN_LOST -> R.string.problem_token_lost
        SyncProblem.HEALTH_CONNECT -> R.string.problem_health_connect
        SyncProblem.HEALTH_CONNECT_BUSY -> R.string.problem_health_connect_busy
        SyncProblem.NO_BACKGROUND_ACCESS -> R.string.problem_background
    }

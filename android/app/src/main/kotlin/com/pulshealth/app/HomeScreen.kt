package com.pulshealth.app

import android.content.Intent
import android.health.connect.HealthConnectManager
import android.text.format.DateUtils
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.contracts.ExerciseRouteRequestContract
import com.pulshealth.core.RecordType
import com.pulshealth.core.SyncReason
import com.pulshealth.sync.HealthConnectSource
import com.pulshealth.sync.RunEntry
import com.pulshealth.sync.SyncProblem
import com.pulshealth.sync.SyncState
import java.net.URI
import java.text.NumberFormat
import kotlinx.coroutines.launch

@Composable
fun HomeScreen(app: PulsHealthApp, state: SyncState, onPage: (Page) -> Unit) {
    val context = LocalContext.current
    val missing = RecordType.entries.filter { it.wire !in state.access.types }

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
        permissions.launch(HealthConnectSource.permissions)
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

    Screen(stringResource(R.string.app_name), actions = { Menu(app, onPage) }) {
        Status(state, onSync = ::sync, onAllow = if (missing.size == RecordType.entries.size) allow else null)

        Group(stringResource(R.string.data)) {
            RecordType.entries.forEachIndexed { index, type ->
                if (index > 0) HorizontalDivider(Modifier.padding(start = 16.dp))
                val sent = state.progress[type]?.recordsSent ?: 0
                val name = stringResource(if (type == RecordType.WEIGHT) R.string.type_weight else R.string.type_workouts)
                if (type in missing) {
                    Item(name, stringResource(R.string.no_access), onAllow = if (missing.size == 1) allow else null)
                } else {
                    val count = NumberFormat.getIntegerInstance().format(sent)
                    Item(name, pluralStringResource(R.plurals.sent, sent.toInt(), count))
                }
            }
        }

        val waiting = state.waitingRoutes
        if (missing.size < RecordType.entries.size &&
            (!state.access.background || !state.access.history || waiting.isNotEmpty())
        ) {
            Group(stringResource(R.string.access)) {
                if (!state.access.background) Item(stringResource(R.string.access_background), null, onAllow = allow)
                if (!state.access.history) Item(stringResource(R.string.access_history), null, onAllow = allow)
                if (waiting.isNotEmpty()) {
                    Item(
                        stringResource(R.string.access_maps),
                        pluralStringResource(R.plurals.maps_waiting, waiting.size, waiting.size),
                        onAllow = {
                            askedRoute = waiting.first()
                            route.launch(waiting.first())
                        },
                    )
                }
            }
        }

        Group {
            Item(stringResource(R.string.pro), freeText(), modifier = Modifier.clickable { onPage(Page.PRO) })
        }

        if (state.runs.isNotEmpty()) {
            Group(stringResource(R.string.activity)) {
                state.runs.take(10).forEachIndexed { index, run ->
                    if (index > 0) HorizontalDivider(Modifier.padding(start = 16.dp))
                    Item(reason(run), "${result(run)} · ${ago(run.time)}")
                }
            }
        }
    }
}

@Composable
private fun Status(state: SyncState, onSync: () -> Unit, onAllow: (() -> Unit)?) = Group {
    val last = state.runs.firstOrNull()
    val problem = last?.problem?.let { name -> SyncProblem.entries.find { it.name == name } }
    val noAccess = onAllow != null
    Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        val headline = when {
            !state.healthConnect -> stringResource(R.string.health_connect_missing)
            state.syncing -> stringResource(R.string.status_syncing)
            noAccess || last == null -> stringResource(R.string.status_ready)
            problem != null -> stringResource(problem.text)
            else -> stringResource(R.string.status_current)
        }
        val failed = !state.syncing && !noAccess && problem != null
        Text(
            headline,
            style = MaterialTheme.typography.titleLarge,
            color = if (failed) MaterialTheme.colorScheme.error else Color.Unspecified,
        )
        Text(
            state.server?.let { URI(it.url).host }.orEmpty(),
            color = MaterialTheme.colorScheme.onSurfaceVariant,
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

@Composable
private fun Item(
    title: String,
    value: String?,
    modifier: Modifier = Modifier,
    onAllow: (() -> Unit)? = null,
) = Row(
    modifier.fillMaxWidth().heightIn(min = 52.dp).padding(start = 16.dp, end = if (onAllow == null) 16.dp else 4.dp),
    horizontalArrangement = Arrangement.spacedBy(12.dp),
    verticalAlignment = Alignment.CenterVertically,
) {
    Text(title, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge)
    if (value != null) Text(value, color = MaterialTheme.colorScheme.onSurfaceVariant)
    if (onAllow != null) TextButton(onAllow) { Text(stringResource(R.string.allow)) }
}

@Composable
private fun Menu(app: PulsHealthApp, onPage: (Page) -> Unit) {
    var open by remember { mutableStateOf(false) }
    var asks by rememberSaveable { mutableStateOf(false) }
    IconButton({ open = true }) { Icon(painterResource(R.drawable.ic_more), stringResource(R.string.more)) }
    DropdownMenu(open, { open = false }) {
        DropdownMenuItem({ Text(stringResource(R.string.privacy)) }, { open = false; onPage(Page.PRIVACY) })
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

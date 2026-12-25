package com.pulshealth.app.connections

import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.LinearWavyProgressIndicator
import androidx.compose.material3.toShape
import androidx.compose.material3.MaterialShapes
import androidx.compose.ui.Alignment
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.background
import com.pulshealth.app.ui.ShapeIcon
import android.text.format.DateUtils
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.health.connect.client.contracts.ExerciseRouteRequestContract
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.access.openSystemUpdate
import com.pulshealth.app.access.rememberHealthAccess
import com.pulshealth.app.export.AggregatesPicker
import com.pulshealth.app.export.ExportDraft
import com.pulshealth.app.export.amounts
import com.pulshealth.app.export.series
import com.pulshealth.app.types.QuickChoices
import com.pulshealth.app.types.TypePicker
import com.pulshealth.app.types.rememberOfferedTypes
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.MainButton
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.RecordType
import com.pulshealth.core.SyncReason
import com.pulshealth.sync.HealthConnectSource
import com.pulshealth.sync.RunEntry
import com.pulshealth.sync.Server
import com.pulshealth.sync.ServerState
import com.pulshealth.sync.SyncProblem
import com.pulshealth.sync.SyncState
import com.pulshealth.sync.aggregateSeries
import com.pulshealth.sync.key
import java.net.URI
import java.text.NumberFormat
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.launch

@Composable
fun ServerScreen(
    app: PulsHealthApp,
    state: SyncState,
    server: ServerState,
    onBack: () -> Unit,
    onSamples: () -> Unit,
    onAggregates: () -> Unit,
    onActivity: () -> Unit,
    onSettings: () -> Unit,
    onType: (RecordType) -> Unit,
) {
    val id = server.server.id
    val types = server.server.types
    val wanted = server.server.typesToRead
    val missing = wanted.filterTo(LinkedHashSet()) { it.wire !in state.access.types }

    fun sync() {
        app.scope.launch { app.sync.sync(SyncReason.MANUAL, only = id) }
    }
    val askAccess = rememberHealthAccess(onAnswer = ::sync)
    val allow = { askAccess(wanted) }

    // Ends with the page, which the question about a map needs.
    val scope = rememberCoroutineScope()
    var askedRoute by rememberSaveable { mutableStateOf<String?>(null) }
    val route = rememberLauncherForActivityResult(ExerciseRouteRequestContract()) { path ->
        askedRoute?.let { record ->
            app.scope.launch {
                app.sync.send(id, record, path)
                // "Always allow" opens all the others at once.
                if (path != null) app.sync.sync(SyncReason.FOREGROUND)
            }
        }
    }

    Screen(server.server.title, onBack, actions = { Menu(app, server.server) }) {
        Status(
            state, server,
            onSync = ::sync,
            onAllow = if (wanted.isNotEmpty() && missing.size == wanted.size) allow else null,
            onResume = { app.scope.launch { app.sync.update(id) { it.copy(paused = false) }; app.sync.sync(SyncReason.MANUAL, id) } },
        )

        Group {
            Item(
                stringResource(R.string.raw_samples),
                value = pluralStringResource(R.plurals.types, types.size, types.size), onClick = onSamples,
            )
            TypeRows(state, server, onType)
        }
        if (server.server.takesAggregates) {
            val summed = server.server.aggregates.distinctBy { it.type }.size
            Group {
                Item(
                    stringResource(R.string.export_aggregates),
                    value = pluralStringResource(R.plurals.types, summed, summed), onClick = onAggregates,
                )
            }
        }
        Group {
            FirstDay(server.server) { from -> app.scope.launch { change(app, id) { it.copy(from = from) } } }
            Line()
            Item(stringResource(R.string.activity), onClick = onActivity)
            Line()
            Item(stringResource(R.string.connection_settings), onClick = onSettings)
        }

        val waiting = if (server.server.maps) server.waitingRoutes else emptyList()
        if (missing.size < wanted.size &&
            (missing.isNotEmpty() || !state.access.background || !state.access.history || waiting.isNotEmpty())
        ) {
            Group(stringResource(R.string.access)) {
                if (missing.isNotEmpty()) {
                    Item(
                        pluralStringResource(R.plurals.types_missing, missing.size, missing.size),
                        trailing = allowButton(onAllow = allow),
                    )
                }
                Always(state.access, allow)
                if (waiting.isNotEmpty()) {
                    Item(
                        stringResource(R.string.access_maps),
                        value = pluralStringResource(R.plurals.maps_waiting, waiting.size, waiting.size),
                        trailing = allowButton {
                            scope.launch {
                                val workout = app.exporter.mapToAsk(waiting)
                                askedRoute = workout
                                route.launch(workout)
                            }
                        },
                    )
                }
            }
        }
    }
}

/** Changes what a server gets, and sends what that adds. */
private suspend fun change(app: PulsHealthApp, id: Long, change: (Server) -> Server) {
    app.sync.update(id, change)
    app.sync.sync(SyncReason.MANUAL, only = id)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun FirstDay(server: Server, onChange: (Long?) -> Unit) {
    var open by rememberSaveable { mutableStateOf(false) }
    Item(
        stringResource(R.string.sync_from),
        value = server.from?.let { day(it) } ?: stringResource(R.string.from_all),
        onClick = { open = true },
    )
    if (!open) return
    // The picker speaks in midnights of UTC, whatever the phone's zone.
    val zone = ZoneId.systemDefault()
    val today = LocalDate.now().toEpochDay() * DateUtils.DAY_IN_MILLIS
    val picker = rememberDatePickerState(
        initialSelectedDateMillis = server.from?.let {
            Instant.ofEpochMilli(it).atZone(zone).toLocalDate().toEpochDay() * DateUtils.DAY_IN_MILLIS
        },
        selectableDates = object : SelectableDates {
            override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis <= today
        },
    )
    DatePickerDialog(
        onDismissRequest = { open = false },
        confirmButton = {
            TextButton(
                {
                    open = false
                    val chosen = LocalDate.ofEpochDay(picker.selectedDateMillis!! / DateUtils.DAY_IN_MILLIS)
                    onChange(chosen.atStartOfDay(zone).toInstant().toEpochMilli())
                },
                enabled = picker.selectedDateMillis != null,
            ) { Text(stringResource(R.string.apply)) }
        },
        dismissButton = {
            TextButton({ open = false; onChange(null) }) { Text(stringResource(R.string.from_all_button)) }
        },
    ) { DatePicker(picker) }
}

/** Everything of which something is sent, whole or worked out. */
private val Server.typesToRead: Set<RecordType>
    get() = types + aggregates.mapNotNull { RecordType.named(it.type) }

/** What this server gets. Nothing changes until Apply. */
@Composable
fun SamplesScreen(app: PulsHealthApp, server: ServerState, onBack: () -> Unit) {
    var names by rememberSaveable { mutableStateOf(server.server.types.map { it.wire }) }
    var maps by rememberSaveable { mutableStateOf(server.server.maps) }
    val offered = rememberOfferedTypes()
    val chosen = offered.filterTo(LinkedHashSet()) { it.wire in names }
    val choose = { new: Set<RecordType> -> names = new.map { it.wire } }

    fun apply() {
        app.scope.launch { change(app, server.server.id) { it.copy(types = chosen, maps = maps) } }
        onBack()
    }
    val askAccess = rememberHealthAccess(onAnswer = ::apply)

    Screen(
        stringResource(R.string.raw_samples), onBack,
        actions = {
            TextButton(
                { if ((chosen - server.server.types).isEmpty()) apply() else askAccess(chosen) },
                enabled = chosen != server.server.types || maps != server.server.maps,
            ) { Text(stringResource(R.string.apply)) }
            QuickChoices(offered, chosen, choose)
        },
    ) {
        TypePicker(chosen, choose, offered)
        if (RecordType.WORKOUT in chosen) {
            Group {
                Item(
                    stringResource(R.string.access_maps),
                    Modifier.toggleable(maps, role = Role.Switch) { maps = it },
                    trailing = { Switch(maps, onCheckedChange = null, Modifier.padding(end = 12.dp)) },
                )
            }
        }
    }
}

/** The values this server gets, worked out on the phone. Nothing changes until Apply. */
@Composable
internal fun ServerAggregatesScreen(app: PulsHealthApp, state: SyncState, server: ServerState, onBack: () -> Unit) {
    val before = server.server.aggregates
    // Kept by name, for when the phone is turned or the app is put aside.
    var keys by rememberSaveable { mutableStateOf(before.map { it.key }) }
    val chosen = keys.mapNotNullTo(LinkedHashSet(), ::aggregateSeries)

    fun apply() {
        app.scope.launch { change(app, server.server.id) { it.copy(aggregates = chosen) } }
        onBack()
    }
    val askAccess = rememberHealthAccess(onAnswer = ::apply)
    AggregatesPicker(
        ExportDraft(aggregates = chosen.amounts()), { draft -> keys = draft.aggregates.series().map { it.key } }, onBack,
        match = server.server.types,
    ) {
        TextButton(
            {
                val types = (chosen - before).mapNotNull { RecordType.named(it.type) }.filterTo(LinkedHashSet()) { it.wire !in state.access.types }
                if (types.isEmpty()) apply() else askAccess(types)
            },
            enabled = chosen != before,
        ) { Text(stringResource(R.string.apply)) }
    }
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun Status(
    state: SyncState,
    server: ServerState,
    onSync: () -> Unit,
    onAllow: (() -> Unit)?,
    onResume: () -> Unit,
) = Group {
    val paused = server.server.paused
    Column(Modifier.background(MaterialTheme.colorScheme.primaryContainer).padding(20.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        val failed = !server.syncing && !paused && onAllow == null && server.problem != null
        val ink = MaterialTheme.colorScheme.onPrimaryContainer
        val quiet = ink.copy(alpha = 0.8f)
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
            val mark = if (failed) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.primary
            ShapeIcon(
                if (failed) R.drawable.ic_warning else if (server.syncing) R.drawable.ic_sync else R.drawable.ic_done,
                MaterialShapes.Cookie9Sided.toShape(), mark, MaterialTheme.colorScheme.onPrimary, size = 72.dp,
            )
            Column {
                Text(headline(state, server), style = MaterialTheme.typography.headlineMedium, color = if (failed) mark else ink)
                val at = server.syncedAt
                if (at != null && !server.syncing) Text(stringResource(R.string.last_sync, ago(at)), color = quiet)
            }
        }
        Spacer(Modifier.height(8.dp))
        if (server.server.name != null) Text(URI(server.server.url).host, color = quiet)
        val sent = server.progress.values.sumOf { it.recordsSent }
        if (sent > 0) {
            Text(pluralStringResource(R.plurals.sent, sent.toInt(), NumberFormat.getIntegerInstance().format(sent)), color = quiet)
        }
        if (server.syncing) LinearWavyProgressIndicator(Modifier.fillMaxWidth().padding(vertical = 8.dp))
        MainButton(
            stringResource(
                when {
                    paused -> R.string.resume
                    onAllow != null -> R.string.allow_health
                    else -> R.string.sync_now
                },
            ),
            if (paused) onResume else onAllow ?: onSync,
            Modifier.padding(top = 12.dp),
            enabled = state.healthConnect && !server.syncing && server.server.typesToRead.isNotEmpty(),
        )
    }
}

private val ServerState.problem get() = SyncProblem.entries.find { it.name == runs.firstOrNull()?.problem }

@Composable
internal fun headline(state: SyncState, server: ServerState): String = stringResource(
    when {
        !state.healthConnect -> R.string.health_connect_missing
        server.server.paused -> R.string.status_paused
        server.syncing -> if (server.isSendingHistory) R.string.status_history else R.string.status_syncing
        server.runs.isEmpty() || server.server.typesToRead.none { it.wire in state.access.types } -> R.string.status_ready
        else -> server.problem?.text ?: R.string.status_current
    },
)

private val ServerState.isSendingHistory
    get() = server.types.any { progress[it]?.historyComplete != true }

/** Reading at any time, and everything there is: what Health Connect allows apart from the types. */
@Composable
internal fun Always(access: HealthAccess, onAllow: () -> Unit) {
    val context = LocalContext.current
    val old = remember { HealthConnectSource.needUpdate(context) }
    val update = allowButton(R.string.update) { context.openSystemUpdate() }
    if (!access.background) {
        Item(
            stringResource(R.string.access_background),
            trailing = if (HealthConnectSource.BACKGROUND in old) update else allowButton(onAllow = onAllow),
        )
    }
    if (!access.history) {
        Item(
            stringResource(R.string.access_history),
            trailing = if (HealthConnectSource.HISTORY in old) update else allowButton(onAllow = onAllow),
        )
    }
}

internal fun allowButton(@StringRes text: Int = R.string.allow, onAllow: () -> Unit): @Composable () -> Unit = {
    TextButton(onAllow) { Text(stringResource(text)) }
}

private enum class Question { RENAME, DISCONNECT }

@Composable
private fun Menu(app: PulsHealthApp, server: Server) {
    var open by remember { mutableStateOf(false) }
    var question by rememberSaveable { mutableStateOf<Question?>(null) }
    val close = { question = null }
    IconButton({ open = true }) { Icon(painterResource(R.drawable.ic_more), stringResource(R.string.more)) }
    DropdownMenu(open, { open = false }) {
        DropdownMenuItem({ Text(stringResource(R.string.rename)) }, { open = false; question = Question.RENAME })
        if (!server.paused) {
            DropdownMenuItem(
                { Text(stringResource(R.string.pause)) },
                { open = false; app.scope.launch { app.sync.update(server.id) { it.copy(paused = true) } } },
            )
        }
        DropdownMenuItem({ Text(stringResource(R.string.disconnect)) }, { open = false; question = Question.DISCONNECT })
    }
    when (question) {
        null -> Unit
        Question.RENAME -> {
            val name = rememberTextFieldState(server.title)
            AlertDialog(
                onDismissRequest = close,
                title = { Text(stringResource(R.string.rename)) },
                text = { OutlinedTextField(name, lineLimits = TextFieldLineLimits.SingleLine) },
                confirmButton = {
                    TextButton({
                        val new = name.text.trim().toString().takeIf { it.isNotEmpty() && it != URI(server.url).host }
                        app.scope.launch { app.sync.update(server.id) { it.copy(name = new) } }
                        close()
                    }) { Text(stringResource(R.string.save)) }
                },
                dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } },
            )
        }
        Question.DISCONNECT -> AlertDialog(
            onDismissRequest = close,
            title = { Text(stringResource(R.string.disconnect_title)) },
            text = { Text(stringResource(R.string.disconnect_text)) },
            confirmButton = {
                TextButton({ close(); app.scope.launch { app.sync.disconnect(server.id) } }) {
                    Text(stringResource(R.string.disconnect), color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

internal fun ago(time: Long): String =
    DateUtils.getRelativeTimeSpanString(time, maxOf(time, System.currentTimeMillis()), DateUtils.MINUTE_IN_MILLIS)
        .toString()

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

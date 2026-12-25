package com.pulshealth.app.connections

import com.pulshealth.app.ui.segment
import com.pulshealth.app.ui.ShapeIcon
import com.pulshealth.app.ui.shape
import com.pulshealth.app.ui.tones
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.types.TypeIcon
import com.pulshealth.app.types.category
import com.pulshealth.app.types.icon
import com.pulshealth.app.types.label
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.MainButton
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.RecordType
import com.pulshealth.core.SyncReason
import com.pulshealth.core.TypeProgress
import com.pulshealth.sync.ServerState
import com.pulshealth.sync.SyncProblem
import com.pulshealth.sync.SyncState
import com.pulshealth.sync.TypeStatus
import java.text.NumberFormat
import kotlinx.coroutines.launch

/** What a server shows before Show All. */
private const val SHORT = 5

/** The types a server gets and how each is doing: those with a problem first, then the latest synced. */
@Composable
internal fun TypeRows(state: SyncState, server: ServerState, onType: (RecordType) -> Unit) {
    var all by rememberSaveable { mutableStateOf(false) }
    val types = server.server.types.sortedWith(
        compareBy<RecordType> { if (server.status(it).problem != null || !state.canRead(it)) 0 else 1 }
            .thenByDescending { server.progress(it).recordsSent },
    )
    for (type in if (all) types else types.take(SHORT)) {
        Line()
        val status = server.status(type)
        val sent = server.progress(type).recordsSent
        Item(
            stringResource(type.label),
            detail = when {
                !state.canRead(type) -> stringResource(R.string.no_access)
                status.problem != null -> stringResource(problem(status.problem))
                status.syncedAt == null -> stringResource(R.string.type_waiting)
                else -> stringResource(R.string.type_synced, ago(status.syncedAt!!))
            },
            value = if (sent > 0) NumberFormat.getIntegerInstance().format(sent) else null,
            onClick = { onType(type) },
            leading = { tones(type.category.color).let { ShapeIcon(type.icon, type.category.shape, it.ground, it.ink, size = 40.dp) } },
        )
    }
    if (types.size > SHORT) {
        Line()
        TextButton({ all = !all }, Modifier.segment().fillMaxWidth().heightIn(min = 56.dp)) {
            Text(if (all) stringResource(R.string.show_less) else stringResource(R.string.show_all, types.size))
        }
    }
}

/** One type on one server. */
@Composable
internal fun TypeSyncScreen(app: PulsHealthApp, state: SyncState, server: ServerState, type: RecordType, onBack: () -> Unit) {
    val progress = server.progress(type)
    val status = server.status(type)
    val id = server.server.id
    var asks by rememberSaveable { mutableStateOf(false) }
    val none = stringResource(R.string.type_none)
    val canSync = !server.server.paused && !server.syncing && state.canRead(type)
    Screen(stringResource(type.label), onBack) {
        Group {
            Item(stringResource(R.string.type_last_sync), value = status.syncedAt?.let(::ago) ?: stringResource(R.string.type_never))
            Line()
            Item(stringResource(R.string.type_sent), value = NumberFormat.getIntegerInstance().format(progress.recordsSent))
            Line()
            Item(stringResource(R.string.type_oldest), value = progress.readBackTo?.let { day(it) } ?: none)
            Line()
            Item(stringResource(R.string.type_newest), value = progress.newest?.let { day(it) } ?: none)
            Line()
            Item(
                stringResource(R.string.type_history),
                value = stringResource(if (progress.historyComplete) R.string.type_history_sent else R.string.type_history_open),
            )
        }
        if (status.problem != null) {
            Group(stringResource(R.string.type_last_error)) {
                Item(
                    stringResource(problem(status.problem)),
                    detail = listOfNotNull(status.failedAt?.let(::ago), status.detail).joinToString("\n"),
                )
            }
        } else if (!state.canRead(type)) {
            Text(stringResource(R.string.no_access), color = MaterialTheme.colorScheme.error)
        }
        MainButton(
            stringResource(if (server.syncing) R.string.status_syncing else R.string.sync_now),
            { app.scope.launch { app.sync.sync(SyncReason.MANUAL, id, type) } }, enabled = canSync,
        )
        SendAgainButton(canSync) { asks = true }
    }
    if (asks) {
        SendAgainDialog(stringResource(R.string.send_again_type, stringResource(type.label)), onClose = { asks = false }) {
            app.scope.launch { app.sync.sendAgain(id, type) }
        }
    }
}

@Composable
internal fun SendAgainButton(enabled: Boolean, onClick: () -> Unit) =
    OutlinedButton(
        onClick, Modifier.fillMaxWidth().heightIn(min = 52.dp), enabled,
        colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error),
    ) { Text(stringResource(R.string.send_again)) }

@Composable
internal fun SendAgainDialog(text: String, onClose: () -> Unit, onSend: () -> Unit) = AlertDialog(
    onDismissRequest = onClose,
    title = { Text(stringResource(R.string.send_again_title)) },
    text = { Text(text) },
    confirmButton = { TextButton({ onClose(); onSend() }) { Text(stringResource(R.string.send_again_button)) } },
    dismissButton = { TextButton(onClose) { Text(stringResource(R.string.cancel)) } },
)

private fun ServerState.progress(type: RecordType) = progress[type] ?: TypeProgress()

private fun ServerState.status(type: RecordType) = types[type] ?: TypeStatus()

private fun SyncState.canRead(type: RecordType) = type.wire in access.types

private fun problem(name: String?) = (SyncProblem.entries.find { it.name == name } ?: SyncProblem.REFUSED).text

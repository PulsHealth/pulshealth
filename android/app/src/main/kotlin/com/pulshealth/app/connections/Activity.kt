package com.pulshealth.app.connections

import android.content.Context
import android.content.Intent
import android.os.Build
import android.text.format.DateUtils
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import com.pulshealth.app.BuildConfig
import com.pulshealth.app.R
import com.pulshealth.app.types.label
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.RecordType
import com.pulshealth.core.SyncReason
import com.pulshealth.sync.RunEntry
import com.pulshealth.sync.ServerState
import com.pulshealth.sync.SyncProblem
import com.pulshealth.sync.key
import java.text.NumberFormat
import java.time.Instant

/** What the page lists; the report has all of [runs]. */
private const val LISTED = 100

/** Every sync, also those while the app was closed. */
@Composable
fun ActivityScreen(server: ServerState, runs: List<RunEntry>, onBack: () -> Unit) {
    val context = LocalContext.current
    var onlyErrors by rememberSaveable { mutableStateOf(false) }
    var opened by rememberSaveable { mutableStateOf<Long?>(null) }
    Screen(
        stringResource(R.string.activity), onBack,
        actions = {
            if (runs.isNotEmpty()) {
                IconButton({ context.shareReport(server, runs) }) {
                    Icon(painterResource(R.drawable.ic_share), stringResource(R.string.activity_share))
                }
            }
        },
    ) {
        if (runs.any { it.problem != null }) {
            FilterChip(onlyErrors, { onlyErrors = !onlyErrors }, { Text(stringResource(R.string.activity_errors)) })
        }
        val shown = runs.filter { !onlyErrors || it.problem != null }.take(LISTED)
        if (shown.isEmpty()) {
            Text(stringResource(R.string.activity_none), color = MaterialTheme.colorScheme.onSurfaceVariant)
            return@Screen
        }
        Group {
            shown.forEachIndexed { index, run ->
                if (index > 0) Line()
                Item(result(run), detail = "${reason(run)} · ${ago(run.time)}", onClick = { opened = run.time })
            }
        }
    }
    runs.find { it.time == opened }?.let { RunDialog(it) { opened = null } }
}

@Composable
private fun RunDialog(run: RunEntry, onClose: () -> Unit) {
    val context = LocalContext.current
    AlertDialog(
        onDismissRequest = onClose,
        title = { Text(reason(run)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                val time = DateUtils.formatDateTime(context, run.time, DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_SHOW_TIME)
                Text("$time · ${duration(run.duration)}", color = MaterialTheme.colorScheme.onSurfaceVariant)
                Text(result(run))
                val types = RecordType.entries.filter { it.wire in run.types }
                if (types.isNotEmpty()) {
                    val numbers = NumberFormat.getIntegerInstance()
                    Text(types.map { "${stringResource(it.label)}: ${numbers.format(run.types.getValue(it.wire))}" }.joinToString("\n"))
                }
                run.detail?.let { Text(it, color = MaterialTheme.colorScheme.onSurfaceVariant) }
            }
        },
        confirmButton = { TextButton(onClose) { Text(stringResource(R.string.done)) } },
    )
}

private fun duration(millis: Long) = DateUtils.formatElapsedTime((millis + 999) / 1000)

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
        if (run.values > 0) add(pluralStringResource(R.plurals.run_values, run.values, run.values))
        if (run.deleted > 0) add(pluralStringResource(R.plurals.run_deleted, run.deleted, run.deleted))
        if (run.maps > 0) add(pluralStringResource(R.plurals.run_maps, run.maps, run.maps))
    }
    return parts.joinToString(", ").ifEmpty { stringResource(R.string.run_nothing) }
}

private fun Context.shareReport(server: ServerState, runs: List<RunEntry>) = startActivity(
    Intent.createChooser(
        Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, report(server, runs)), null,
    ),
)

/** For whoever helps: counts, times and errors. No reading, address, name or token. */
internal fun report(server: ServerState, runs: List<RunEntry>): String = buildString {
    appendLine("PulsHealth ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE}), Android ${Build.VERSION.RELEASE}, ${Build.MANUFACTURER} ${Build.MODEL}")
    if (server.server.paused) appendLine("Paused")
    appendLine()
    for (type in server.server.types) {
        val progress = server.progress[type]
        val status = server.types[type]
        appendLine(
            listOfNotNull(
                type.wire, "${progress?.recordsSent ?: 0} sent", if (progress?.historyComplete == true) "history sent" else "history open",
                status?.syncedAt?.let { "synced ${Instant.ofEpochMilli(it)}" }, status?.problem, status?.detail,
            ).joinToString(", "),
        )
    }
    for ((series, status) in server.aggregates) {
        appendLine(
            listOfNotNull(
                series.key, status.syncedAt?.let { "synced ${Instant.ofEpochMilli(it)}" }, status.problem, status.detail,
            ).joinToString(", "),
        )
    }
    appendLine()
    // A chooser takes only so much text.
    for (run in runs.take(200)) {
        appendLine(
            listOfNotNull(
                Instant.ofEpochMilli(run.time), run.reason, "${run.duration} ms", "${run.sent} sent", "${run.values} values", "${run.deleted} deleted",
                "${run.maps} maps", run.problem, run.detail,
            ).joinToString(", "),
        )
    }
}

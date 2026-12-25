package com.pulshealth.app.export

import android.text.format.DateUtils
import android.text.format.Formatter
import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.navigation.NavHostController
import com.pulshealth.app.R
import com.pulshealth.app.access.openHealthSettings
import com.pulshealth.app.types.TypeCategory
import com.pulshealth.app.types.label
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.MainButton
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.RecordType
import com.pulshealth.core.export.ExportDataset
import com.pulshealth.core.export.ExportFormat
import com.pulshealth.core.export.ExportIssue
import com.pulshealth.core.export.ExportProgress
import com.pulshealth.core.export.ExportResult
import java.text.NumberFormat
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** Rows before "And 5 more": eighty types that fail alike should not push everything else away. */
private const val ISSUES = 8

@Composable
internal fun RunningScreen(model: ExportModel, progress: ExportProgress) {
    val view = LocalView.current
    DisposableEffect(view) {
        // Android lets no app read while the phone is locked or another app is in front.
        view.keepScreenOn = true
        onDispose { view.keepScreenOn = false }
    }
    Screen(stringResource(R.string.export_running)) {
        Group {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(stringResource(progress.phase.label), style = MaterialTheme.typography.titleMedium)
                // Always a line, so that Cancel never moves.
                Text(progress.type?.let { typeName(it) }.orEmpty(), color = MaterialTheme.colorScheme.onSurfaceVariant)
                LinearProgressIndicator(Modifier.fillMaxWidth())
            }
        }
        Group {
            Item(stringResource(R.string.export_rows_written), value = if (progress.rows > 0) number(progress.rows) else "–")
            Line()
            Item(stringResource(R.string.export_file_size), value = if (progress.bytes > 0) size(progress.bytes) else "–")
        }
        Note(stringResource(R.string.export_keep_open))
        OutlinedButton(
            model::cancel, Modifier.fillMaxWidth().heightIn(min = 52.dp),
            colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error),
        ) { Text(stringResource(R.string.export_cancel)) }
    }
}

private val ExportProgress.Phase.label
    get() = when (this) {
        ExportProgress.Phase.PREPARING -> R.string.export_phase_preparing
        ExportProgress.Phase.SAMPLES -> R.string.export_phase_samples
        ExportProgress.Phase.AGGREGATES -> R.string.export_phase_aggregates
        ExportProgress.Phase.WORKOUTS -> R.string.export_phase_workouts
        ExportProgress.Phase.WAITING -> R.string.export_phase_waiting
        ExportProgress.Phase.FINISHING -> R.string.export_phase_finishing
        ExportProgress.Phase.ZIPPING -> R.string.export_phase_zipping
    }

/** What happened, Share, then what went wrong if anything did. The numbers have a page of their own. */
@Composable
internal fun FinishedScreen(model: ExportModel, finished: ExportModel.State.Finished, nav: NavHostController) {
    val result = finished.result
    val clean = result.isComplete && result.warnings.isEmpty()
    val context = LocalContext.current
    var leaving by rememberSaveable { mutableStateOf(false) }
    Screen(stringResource(R.string.tab_export)) {
        Column(
            Modifier.fillMaxWidth().padding(vertical = 12.dp).semantics(mergeDescendants = true) {},
            verticalArrangement = Arrangement.spacedBy(6.dp), horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Icon(
                painterResource(if (clean) R.drawable.ic_check_circle else R.drawable.ic_warning), null,
                Modifier.size(56.dp), tint = if (clean) TypeCategory.NUTRITION.color else TypeCategory.ACTIVITY.color,
            )
            Text(
                stringResource(
                    if (clean) R.string.export_complete
                    else if (result.isComplete) R.string.export_with_omissions else R.string.export_incomplete,
                ),
                style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center,
            )
            Text(summary(result), color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
        }

        MainButton(stringResource(R.string.export_share), { context.startActivity(model.shareIntent(result)) }, icon = R.drawable.ic_share)
        OutlinedButton({ model.save(result) }, Modifier.fillMaxWidth().heightIn(min = 52.dp), enabled = model.saved != true) {
            if (model.saved == true) ButtonLabel(R.drawable.ic_check_circle, R.string.export_saved)
            else ButtonLabel(R.drawable.ic_download, R.string.export_save)
        }
        if (model.saved == false) Note(stringResource(R.string.export_not_saved), MaterialTheme.colorScheme.error)
        TextButton({ leaving = true }, Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
            Text(stringResource(if (result.isComplete) R.string.export_new else R.string.export_again))
        }

        NotInTheFiles(result)
        Group { Item(stringResource(R.string.export_details), onClick = { nav.navigate(DETAILS) }) }
    }

    if (leaving) {
        AlertDialog(
            onDismissRequest = { leaving = false },
            title = { Text(stringResource(R.string.export_new_title)) },
            text = { Text(stringResource(R.string.export_new_text)) },
            confirmButton = {
                TextButton({ leaving = false; model.discard() }) {
                    Text(stringResource(R.string.export_new), color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton({ leaving = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

@Composable
private fun ButtonLabel(icon: Int, @StringRes text: Int) = Row(
    horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically,
) {
    Icon(painterResource(icon), null, Modifier.size(20.dp))
    Text(stringResource(text))
}

/** "23 rows · 3 files · 5 KB" */
@Composable
private fun summary(result: ExportResult): String {
    val rows = pluralStringResource(R.plurals.export_rows, result.totalRows.coerceAtMost(Int.MAX_VALUE.toLong()).toInt(), number(result.totalRows))
    val files = if (result.zippedFiles.isEmpty()) pluralStringResource(R.plurals.export_file_count, result.files.size, result.files.size)
    else stringResource(R.string.export_one_zip)
    return listOf(rows, files, size(result.bytes)).joinToString(" · ")
}

@Composable
internal fun NotInTheFiles(result: ExportResult) {
    val context = LocalContext.current
    if (!result.isComplete) {
        Group(stringResource(R.string.export_missing)) {
            result.onlySince?.let {
                Issue(
                    stringResource(R.string.export_only_since, DateUtils.formatDateTime(context, it, DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_SHOW_YEAR)),
                    stringResource(R.string.export_only_since_why),
                )
                if (result.failures.isNotEmpty()) Line()
            }
            Issues(result.failures)
        }
        if (result.onlySince != null || result.failures.any { it.kind == ExportIssue.Kind.NO_ACCESS }) {
            OutlinedButton({ context.openHealthSettings() }) { Text(stringResource(R.string.allow_health)) }
        }
    }
    if (result.warnings.isNotEmpty()) {
        Group(stringResource(R.string.export_omissions)) { Issues(result.warnings) }
    }
}

@Composable
private fun Issues(issues: List<ExportIssue>) {
    issues.take(ISSUES).forEachIndexed { index, issue ->
        if (index > 0) Line()
        val name = issue.type?.let { typeName(it) }.orEmpty()
        when (issue.kind) {
            ExportIssue.Kind.NO_ACCESS -> Issue(name, stringResource(R.string.export_no_access))
            ExportIssue.Kind.NOT_READ -> Issue(name, stringResource(R.string.export_not_read))
            ExportIssue.Kind.MAPS_NOT_ALLOWED ->
                Issue(stringResource(R.string.export_maps_missing), pluralStringResource(R.plurals.export_maps_not_allowed, issue.count, issue.count))
            ExportIssue.Kind.WORKOUTS_WITHOUT -> Issue(name, stringResource(R.string.export_workouts_without))
        }
    }
    if (issues.size > ISSUES) {
        Line()
        Item(stringResource(R.string.export_and_others, issues.size - ISSUES))
    }
}

@Composable
private fun Issue(title: String, why: String) = Column(Modifier.padding(horizontal = 16.dp, vertical = 10.dp)) {
    Text(title, style = MaterialTheme.typography.bodyLarge)
    Text(why, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
}

@Composable
internal fun DetailsScreen(finished: ExportModel.State.Finished, onBack: () -> Unit) {
    val (result, draft) = finished
    val included = stringResource(R.string.export_included)
    Screen(stringResource(R.string.export_details), onBack) {
        Facts(
            R.string.export_chosen,
            buildList {
                add(stringResource(R.string.export_range) to range(draft))
                val types = draft.types - RecordType.WORKOUT
                if (types.isNotEmpty()) add(stringResource(R.string.raw_samples) to number(types.size.toLong()))
                if (draft.aggregates.isNotEmpty()) {
                    add(stringResource(R.string.export_aggregates) to number(draft.aggregates.size.toLong()))
                }
                if (RecordType.WORKOUT in draft.types) {
                    add(stringResource(R.string.export_workouts) to included)
                    if (draft.routes) add(stringResource(R.string.export_route) to included)
                    if (draft.workoutDetails) add(stringResource(R.string.export_workout_details) to included)
                }
            },
        )
        Facts(R.string.export_rows_title, ExportDataset.entries.mapNotNull { set -> result.rows[set]?.let { stringResource(set.label) to number(it) } })
        Facts(
            R.string.export_files,
            buildList {
                add(
                    stringResource(R.string.export_format) to when (draft.format) {
                        ExportFormat.CSV -> stringResource(R.string.export_csv)
                        ExportFormat.JSON -> stringResource(R.string.export_json)
                        ExportFormat.JSONL -> stringResource(R.string.export_jsonl)
                    },
                )
                if (draft.format == ExportFormat.CSV) add(stringResource(R.string.export_layout) to stringResource(draft.csv.layout.label))
                if (result.zippedFiles.isEmpty()) {
                    add(stringResource(R.string.export_files) to number(result.files.size.toLong()))
                } else {
                    add(stringResource(R.string.export_zipped_files) to number(result.zippedFiles.size.toLong()))
                    add(stringResource(R.string.export_unzipped) to size(result.unzippedBytes))
                }
                add(stringResource(R.string.export_size) to size(result.bytes))
                add(stringResource(R.string.export_time) to DateUtils.formatElapsedTime((result.duration + 999) / 1_000))
            },
        )
    }
}

@Composable
private fun Facts(@StringRes title: Int, facts: List<Pair<String, String>>) = Group(stringResource(title)) {
    facts.forEachIndexed { index, (name, value) ->
        if (index > 0) Line()
        Item(name, value = value)
    }
}

private val ExportDataset.label
    get() = when (this) {
        ExportDataset.SAMPLES -> R.string.export_samples
        ExportDataset.WORKOUTS -> R.string.export_workouts
        ExportDataset.AGGREGATES -> R.string.export_aggregate_values
        ExportDataset.WORKOUT_ROUTES -> R.string.export_route_points
        ExportDataset.WORKOUT_SERIES -> R.string.export_stream_points
    }

@Composable
private fun range(draft: ExportDraft): String {
    if (draft.range != ExportRange.CUSTOM) return stringResource(draft.range.title)
    val format = DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)
    return listOf(draft.firstDay, draft.lastDay).distinct().joinToString(" – ") { day: LocalDate -> day.format(format) }
}

@Composable
private fun typeName(type: String): String = RecordType.named(type)?.let { stringResource(it.label) } ?: type

private fun number(value: Long): String = NumberFormat.getInstance().format(value)

@Composable
private fun size(bytes: Long): String = Formatter.formatShortFileSize(LocalContext.current, bytes)

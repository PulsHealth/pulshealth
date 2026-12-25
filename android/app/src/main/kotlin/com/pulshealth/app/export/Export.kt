package com.pulshealth.app.export

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.annotation.DrawableRes
import androidx.annotation.StringRes
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.health.connect.client.contracts.ExerciseRouteRequestContract
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.Tab
import com.pulshealth.app.access.openHealthSettings
import com.pulshealth.app.access.rememberHealthAccess
import com.pulshealth.app.types.TypeCategory
import com.pulshealth.app.types.TypeIcon
import com.pulshealth.app.types.label
import com.pulshealth.app.types.rememberOfferedTypes
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.MainButton
import com.pulshealth.app.ui.Screen
import com.pulshealth.app.ui.SwitchItem
import com.pulshealth.core.RecordType
import com.pulshealth.core.export.ExportException
import com.pulshealth.core.export.ExportFormat
import com.pulshealth.sync.toRoute
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlin.coroutines.cancellation.CancellationException

internal const val SAMPLES = "export/samples"
internal const val AGGREGATES = "export/aggregates"
internal const val WORKOUTS = "export/workouts"
internal const val OPTIONS = "export/options"
internal const val DETAILS = "export/details"

/** Choosing data and dates, and the files that come of it. Nothing here needs a server. */
fun NavGraphBuilder.export(app: PulsHealthApp, nav: NavHostController) {
    val back: () -> Unit = { nav.popBackStack() }
    composable(Tab.EXPORT.home) {
        when (val state = app.export.state) {
            ExportModel.State.Choosing -> ChoosingScreen(app.export, nav)
            is ExportModel.State.Running -> RunningScreen(app.export, state.progress)
            is ExportModel.State.Finished -> FinishedScreen(app.export, state, nav)
        }
    }
    composable(SAMPLES) { SamplesPicker(app.export, back) }
    composable(AGGREGATES) { AggregatesPicker(app.export.draft, { app.export.change { it } }, back) }
    composable(WORKOUTS) { WorkoutsScreen(app.export, back) }
    composable(OPTIONS) { OptionsScreen(app.export, back) }
    composable(DETAILS) {
        (app.export.state as? ExportModel.State.Finished)?.let { DetailsScreen(it, back) }
    }
}

@Composable
internal fun ChoosingScreen(model: ExportModel, nav: NavHostController) {
    val draft = model.draft
    val offered = rememberOfferedTypes()
    var clearing by rememberSaveable { mutableStateOf(false) }
    var asksAbout by rememberSaveable { mutableStateOf("") }
    val map = rememberLauncherForActivityResult(ExerciseRouteRequestContract()) { route ->
        model.start(route?.toRoute(asksAbout))
    }
    val askMap = { workout: String ->
        asksAbout = workout
        map.launch(workout)
    }
    val ask = rememberHealthAccess { model.answered(askMap) }

    Screen(
        stringResource(R.string.tab_export),
        actions = {
            if (!draft.isEmpty) TextButton({ clearing = true }) { Text(stringResource(R.string.export_clear)) }
        },
        // Create Export stays clear of the tabs.
        compact = true,
    ) {
        model.ending?.let { Ending(it) }
        Group(stringResource(R.string.export_data)) {
            ChosenRow(
                R.string.raw_samples, offered.filter { it in draft.types && it != RecordType.WORKOUT },
                R.drawable.ic_vital_signs, TypeCategory.HEART.color,
            ) { nav.navigate(SAMPLES) }
            Line()
            ChosenRow(
                R.string.export_aggregates, offered.filter { it in draft.aggregates },
                R.drawable.ic_bar_chart, TypeCategory.ACTIVITY.color,
            ) { nav.navigate(AGGREGATES) }
            Line()
            WorkoutsRow(draft) { nav.navigate(WORKOUTS) }
        }

        Group(stringResource(R.string.export_range)) {
            Choice(ExportRange.entries, draft.range, { it.label }) { model.change { copy(range = it) } }
            if (draft.range == ExportRange.CUSTOM) {
                Line()
                DayItem(R.string.export_start, draft.firstDay, null, draft.lastDay) { model.change { copy(firstDay = it) } }
                Line()
                DayItem(R.string.export_end, draft.lastDay, draft.firstDay, LocalDate.now()) { model.change { copy(lastDay = it) } }
            }
        }
        if (draft.range == ExportRange.ALL) Note(stringResource(R.string.export_range_all_note))

        Group(stringResource(R.string.export_format)) {
            Choice(ExportFormat.entries, draft.format, { it.label }) { model.change { copy(format = it) } }
            Line()
            // Same height for every format: JSON has nothing else to choose.
            if (draft.format == ExportFormat.CSV) {
                Item(stringResource(R.string.export_more_options), onClick = { nav.navigate(OPTIONS) })
            } else {
                SwitchItem(R.string.export_zip, draft.zipped) { model.change { copy(zipped = it) } }
            }
        }
        when (draft.format) {
            ExportFormat.CSV -> draft.problem?.let { Note(stringResource(it), MaterialTheme.colorScheme.error) }
            ExportFormat.JSON -> Note(stringResource(R.string.export_json_note))
            ExportFormat.JSONL -> Note(stringResource(R.string.export_jsonl_note))
        }

        MainButton(
            stringResource(R.string.export_create), { model.create(offered.toSet(), ask, askMap) },
            Modifier.padding(top = 8.dp), enabled = !draft.isEmpty && draft.problem == null,
        )
    }

    if (clearing) {
        AlertDialog(
            onDismissRequest = { clearing = false },
            title = { Text(stringResource(R.string.export_clear_title)) },
            text = { Text(stringResource(R.string.export_clear_text)) },
            confirmButton = {
                TextButton({ clearing = false; model.clearSelection() }) {
                    Text(stringResource(R.string.export_clear_button), color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton({ clearing = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

internal val ExportFormat.label
    get() = when (this) {
        ExportFormat.CSV -> R.string.export_csv
        ExportFormat.JSON -> R.string.export_json
        ExportFormat.JSONL -> R.string.export_jsonl
    }

/** Opens a page and names what is chosen there, so that no second list is needed. */
@Composable
private fun DataRow(
    @StringRes title: Int,
    detail: String?,
    value: String?,
    @DrawableRes icon: Int,
    color: Color,
    onClick: () -> Unit,
) = Row(
    Modifier.clickable(onClick = onClick).fillMaxWidth().heightIn(min = 60.dp).padding(horizontal = 16.dp, vertical = 8.dp),
    horizontalArrangement = Arrangement.spacedBy(12.dp),
    verticalAlignment = Alignment.CenterVertically,
) {
    TypeIcon(icon, color)
    Column(Modifier.weight(1f)) {
        Text(stringResource(title), style = MaterialTheme.typography.bodyLarge)
        if (detail != null) {
            Text(
                detail, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
        }
    }
    if (value != null) Text(value, color = MaterialTheme.colorScheme.onSurfaceVariant)
    Icon(painterResource(R.drawable.ic_chevron), null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
}

@Composable
internal fun ChosenRow(
    @StringRes title: Int,
    chosen: List<RecordType>,
    @DrawableRes icon: Int,
    color: Color,
    onClick: () -> Unit,
) {
    val names = chosen.map { stringResource(it.label) }
    val first = names.take(2).joinToString(", ")
    val detail = if (names.size > 3) stringResource(R.string.export_and_more, first, names.size - 2) else names.joinToString(", ")
    DataRow(
        title, detail.ifEmpty { null }, if (names.isEmpty()) stringResource(R.string.export_choose) else null, icon, color, onClick,
    )
}

@Composable
private fun WorkoutsRow(draft: ExportDraft, onClick: () -> Unit) {
    val included = RecordType.WORKOUT in draft.types
    val detail = when {
        !included -> null
        draft.routes && draft.workoutDetails -> R.string.export_with_both
        draft.routes -> R.string.export_with_maps
        draft.workoutDetails -> R.string.export_with_details
        else -> null
    }
    DataRow(
        R.string.export_workouts, detail?.let { stringResource(it) },
        stringResource(if (included) R.string.export_on else R.string.export_off),
        R.drawable.ic_directions_run, TypeCategory.WORKOUTS.color, onClick,
    )
}

/** One of a few, side by side. */
@Composable
internal fun <T> Choice(all: List<T>, chosen: T, label: (T) -> Int, onChange: (T) -> Unit) =
    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(12.dp)) {
        all.forEachIndexed { index, item ->
            SegmentedButton(
                item == chosen, { onChange(item) }, SegmentedButtonDefaults.itemShape(index, all.size),
                // The colour says it; a tick would leave no room for five names.
                icon = {},
                contentPadding = PaddingValues(horizontal = 4.dp),
            ) {
                Text(stringResource(label(item)), maxLines = 1, softWrap = false, style = MaterialTheme.typography.labelMedium)
            }
        }
    }

@Composable
internal fun Note(text: String, color: Color = MaterialTheme.colorScheme.onSurfaceVariant) =
    Text(text, Modifier.padding(horizontal = 4.dp), color = color, style = MaterialTheme.typography.bodyMedium)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun DayItem(@StringRes title: Int, day: LocalDate, first: LocalDate?, last: LocalDate, onChange: (LocalDate) -> Unit) {
    var choosing by rememberSaveable { mutableStateOf(false) }
    Item(stringResource(title), value = day.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM)), onClick = { choosing = true })
    if (!choosing) return
    // The picker counts days in UTC, whatever the phone's zone.
    val state = rememberDatePickerState(
        day.atStartOfDay().toInstant(ZoneOffset.UTC).toEpochMilli(),
        selectableDates = object : SelectableDates {
            override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis.day().let { it <= last && (first == null || it >= first) }
            override fun isSelectableYear(year: Int) = year <= last.year && (first == null || year >= first.year)
        },
    )
    DatePickerDialog(
        { choosing = false },
        confirmButton = {
            TextButton({ choosing = false; state.selectedDateMillis?.let { onChange(it.day()) } }) {
                Text(stringResource(R.string.export_done))
            }
        },
        dismissButton = { TextButton({ choosing = false }) { Text(stringResource(R.string.cancel)) } },
    ) { DatePicker(state) }
}

private fun Long.day(): LocalDate = Instant.ofEpochMilli(this).atZone(ZoneOffset.UTC).toLocalDate()

/** How the last export ended without files. */
@Composable
internal fun Ending(ending: Throwable) {
    if (ending is CancellationException) return Note(stringResource(R.string.export_cancelled))
    val context = LocalContext.current
    val (title, why) = when (ending) {
        is ExportException.NothingFound -> R.string.export_nothing to R.string.export_nothing_why
        is ExportException.NothingRead -> R.string.export_unreadable to R.string.export_unreadable_why
        is ExportException.NotWritten -> R.string.export_not_written to R.string.export_not_written_why
        is ExportException.SummaryTooLarge -> R.string.export_too_large to R.string.export_too_large_why
        else -> R.string.export_failed to R.string.export_failed_why
    }
    Group {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(stringResource(title), style = MaterialTheme.typography.titleMedium)
            Text(stringResource(why), color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (ending is ExportException.NothingRead) {
                OutlinedButton({ context.openHealthSettings() }) { Text(stringResource(R.string.allow_health)) }
            }
        }
    }
}

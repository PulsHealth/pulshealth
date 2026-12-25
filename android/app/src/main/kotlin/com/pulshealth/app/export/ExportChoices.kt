package com.pulshealth.app.export

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.Checkbox
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import com.pulshealth.app.R
import com.pulshealth.app.types.QuickChoices
import com.pulshealth.app.types.TypeCategory
import com.pulshealth.app.types.TypeIcon
import com.pulshealth.app.types.TypePicker
import com.pulshealth.app.types.label
import com.pulshealth.app.types.rememberOfferedTypes
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.RecordType
import com.pulshealth.core.export.CsvDates
import com.pulshealth.core.export.CsvLayout
import com.pulshealth.core.export.CsvOptions
import com.pulshealth.core.export.example
import java.text.NumberFormat

@Composable
internal fun SamplesPicker(model: ExportModel, onBack: () -> Unit) {
    val types = rememberOfferedTypes().filter { it != RecordType.WORKOUT }
    // Workouts have a page of their own and stay as they are.
    val change = { chosen: Set<RecordType> ->
        model.change { copy(types = chosen + this.types.filter { it == RecordType.WORKOUT }) }
    }
    val chosen = model.draft.types - RecordType.WORKOUT
    Screen(stringResource(R.string.raw_samples), onBack, actions = { QuickChoices(types, chosen, change) }) {
        TypePicker(chosen, change, types)
    }
}

@Composable
internal fun AggregatesPicker(draft: ExportDraft, onChange: (ExportDraft) -> Unit, onBack: () -> Unit) {
    val types = rememberOfferedTypes().filter { Amount.of(it).isNotEmpty() }
    val change = { chosen: Set<RecordType> -> onChange(draft.aggregating(chosen)) }
    val aggregates = draft.aggregates
    Screen(stringResource(R.string.export_aggregates), onBack, actions = { QuickChoices(types, aggregates.keys, change) }) {
        TypePicker(
            aggregates.keys, change, types,
            summary = { type -> summary(aggregates[type].orEmpty()) },
            trailing = { type -> AmountMenu(type, aggregates[type].orEmpty()) { onChange(draft.toggling(type, it)) } },
        )
    }
}

@Composable
private fun summary(amounts: Set<Amount>): String? {
    val first = Amount.entries.firstOrNull { it in amounts } ?: return null
    val label = stringResource(first.label)
    return if (amounts.size == 1) label else stringResource(R.string.export_amounts_more, label, amounts.size - 1)
}

/** Total, average and so on. It stays open, since one can want several. */
@Composable
private fun AmountMenu(type: RecordType, chosen: Set<Amount>, onToggle: (Amount) -> Unit) = Box {
    var open by rememberSaveable { mutableStateOf(false) }
    IconButton({ open = true }) {
        Icon(
            painterResource(R.drawable.ic_arrow_drop_down),
            stringResource(R.string.export_amounts_of, stringResource(type.label)),
            tint = MaterialTheme.colorScheme.primary,
        )
    }
    DropdownMenu(open, { open = false }) {
        for (amount in Amount.of(type)) {
            DropdownMenuItem(
                { Text(stringResource(amount.label)) }, { onToggle(amount) },
                leadingIcon = { Checkbox(amount in chosen, null) },
            )
        }
    }
}

@Composable
internal fun WorkoutsScreen(model: ExportModel, onBack: () -> Unit) {
    val draft = model.draft
    val included = RecordType.WORKOUT in draft.types
    Screen(stringResource(R.string.export_workouts), onBack) {
        Group {
            SwitchItem(R.string.export_include_workouts, included) {
                model.change { copy(types = if (it) types + RecordType.WORKOUT else types - RecordType.WORKOUT) }
            }
        }
        Group(stringResource(R.string.export_add_to_workouts)) {
            SwitchItem(R.string.export_route, draft.routes, included, { TypeIcon(R.drawable.ic_map, TypeCategory.NUTRITION.color) }) { model.change { copy(routes = it) } }
            Line()
            SwitchItem(
                R.string.export_workout_details, draft.workoutDetails, included,
                { TypeIcon(R.drawable.ic_ecg_heart, TypeCategory.HEART.color) },
            ) { model.change { copy(workoutDetails = it) } }
        }
    }
}

/** How a CSV export writes what was chosen. Remembered between launches, unlike the choice itself. */
@Composable
internal fun OptionsScreen(model: ExportModel, onBack: () -> Unit) {
    val csv = model.draft.csv
    fun change(edit: CsvOptions.() -> CsvOptions) = model.change { copy(csv = csv.edit()) }
    // One moment for all examples, fixed while the page is open.
    val now = remember { System.currentTimeMillis() }
    Screen(stringResource(R.string.export_more_options), onBack) {
        Group(stringResource(R.string.export_dates)) {
            CsvDates.entries.forEachIndexed { index, dates ->
                if (index > 0) Line()
                Row(
                    Modifier.selectable(csv.dates == dates, role = Role.RadioButton) { change { copy(dates = dates) } }
                        .fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(stringResource(dates.label), style = MaterialTheme.typography.bodyLarge)
                        Text(
                            dates.example(now), style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    RadioButton(csv.dates == dates, null)
                }
            }
        }
        Group(stringResource(R.string.export_columns)) {
            SwitchItem(R.string.export_names, csv.readableNames) { change { copy(readableNames = it) } }
            Line()
            SwitchItem(R.string.export_ids, csv.recordIDs) { change { copy(recordIDs = it) } }
            Line()
            SwitchItem(R.string.export_sources, csv.sourceDetails) { change { copy(sourceDetails = it) } }
            Line()
            SwitchItem(R.string.export_metadata, csv.metadata) { change { copy(metadata = it) } }
        }
        Group(stringResource(R.string.export_files)) {
            MenuItem(R.string.export_layout, CsvLayout.entries, csv.layout, { stringResource(it.label) }) { change { copy(layout = it) } }
            Line()
            MenuItem(R.string.export_split, listOf(null, 100_000, 1_000_000), csv.rowsPerFile, { rows(it) }) { change { copy(rowsPerFile = it) } }
            Line()
            SwitchItem(R.string.export_zip, model.draft.zipped) { model.change { copy(zipped = it) } }
        }
    }
}

@Composable
private fun rows(count: Int?) =
    if (count == null) stringResource(R.string.export_off)
    else pluralStringResource(R.plurals.export_rows, count, NumberFormat.getInstance().format(count))

private val CsvDates.label
    get() = when (this) {
        CsvDates.UNIX -> R.string.export_dates_unix
        CsvDates.DATE_TIME -> R.string.export_dates_readable
        CsvDates.ISO_8601 -> R.string.export_dates_iso
    }

internal val CsvLayout.label
    get() = when (this) {
        CsvLayout.DATASETS -> R.string.export_layout_datasets
        CsvLayout.DATA_TYPES -> R.string.export_layout_types
        CsvLayout.COMBINED -> R.string.export_layout_combined
        CsvLayout.DAILY_SUMMARY -> R.string.export_layout_summary
    }

@Composable
internal fun SwitchItem(
    @StringRes title: Int,
    isOn: Boolean,
    enabled: Boolean = true,
    icon: (@Composable () -> Unit)? = null,
    onChange: (Boolean) -> Unit,
) = Row(
    Modifier.toggleable(isOn, enabled, Role.Switch, onValueChange = onChange).fillMaxWidth().heightIn(min = 52.dp).padding(horizontal = 16.dp),
    horizontalArrangement = Arrangement.spacedBy(12.dp),
    verticalAlignment = Alignment.CenterVertically,
) {
    icon?.invoke()
    Text(
        stringResource(title), Modifier.weight(1f).padding(vertical = 8.dp), style = MaterialTheme.typography.bodyLarge,
        color = MaterialTheme.colorScheme.onSurface.copy(alpha = if (enabled) 1f else 0.38f),
    )
    Switch(isOn && enabled, null, enabled = enabled)
}

/** The choice stands at the end of the row, and a tap on the row changes it. */
@Composable
internal fun <T> MenuItem(@StringRes title: Int, all: List<T>, chosen: T, label: @Composable (T) -> String, onChange: (T) -> Unit) = Box {
    var open by rememberSaveable { mutableStateOf(false) }
    Item(stringResource(title), value = label(chosen), onClick = { open = true })
    Box(Modifier.align(Alignment.BottomEnd)) {
        DropdownMenu(open, { open = false }) {
            for (item in all) DropdownMenuItem({ Text(label(item)) }, { open = false; onChange(item) })
        }
    }
}

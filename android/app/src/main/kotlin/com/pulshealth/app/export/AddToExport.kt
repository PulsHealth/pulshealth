package com.pulshealth.app.export

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import com.pulshealth.app.R
import com.pulshealth.app.types.label
import com.pulshealth.core.RecordType

/** On a type's page: puts it among what the Export tab is about to export. */
@Composable
fun AddToExport(draft: ExportDraft, type: RecordType, onChange: (ExportDraft) -> Unit, onOpen: () -> Unit) {
    var choosing by rememberSaveable { mutableStateOf(false) }
    var added by rememberSaveable { mutableStateOf(false) }
    IconButton({ choosing = true }) { Icon(painterResource(R.drawable.ic_export), stringResource(R.string.export_add)) }
    if (choosing) {
        AddToExportQuestion(draft, type, { choosing = false }) {
            onChange(it)
            choosing = false
            added = true
        }
    }
    if (added) {
        AlertDialog(
            onDismissRequest = { added = false },
            title = { Text(stringResource(R.string.export_added)) },
            confirmButton = { TextButton({ added = false; onOpen() }) { Text(stringResource(R.string.export_open)) } },
            dismissButton = { TextButton({ added = false }) { Text(stringResource(R.string.done)) } },
        )
    }
}

@Composable
internal fun AddToExportQuestion(draft: ExportDraft, type: RecordType, onClose: () -> Unit, onAdd: (ExportDraft) -> Unit) {
    val before = draft.aggregates[type].orEmpty()
    var raw by rememberSaveable { mutableStateOf(type in draft.types || before.isEmpty()) }
    var names by rememberSaveable { mutableStateOf(before.map { it.name }) }
    AlertDialog(
        onDismissRequest = onClose,
        title = { Text(stringResource(type.label)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                Check(stringResource(R.string.raw_samples), raw) { raw = it }
                for (amount in Amount.of(type).filter { it.isCommon || it in before }) {
                    Check(stringResource(amount.label), amount.name in names) { names = if (it) names + amount.name else names - amount.name }
                }
            }
        },
        confirmButton = {
            TextButton(
                {
                    val amounts = Amount.of(type).filterTo(LinkedHashSet()) { it.name in names }
                    onAdd(
                        draft.copy(
                            types = if (raw) draft.types + type else draft.types - type,
                            aggregates = if (amounts.isEmpty()) draft.aggregates - type else draft.aggregates + (type to amounts),
                        ),
                    )
                },
                enabled = raw || names.isNotEmpty(),
            ) { Text(stringResource(R.string.export_add)) }
        },
        dismissButton = { TextButton(onClose) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
private fun Check(text: String, on: Boolean, onChange: (Boolean) -> Unit) = Row(
    Modifier.toggleable(on, role = Role.Checkbox, onValueChange = onChange).fillMaxWidth().padding(vertical = 8.dp),
    verticalAlignment = Alignment.CenterVertically,
) {
    Checkbox(on, null, Modifier.padding(end = 12.dp))
    Text(text, style = MaterialTheme.typography.bodyLarge)
}

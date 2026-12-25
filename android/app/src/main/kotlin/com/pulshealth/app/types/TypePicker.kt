package com.pulshealth.app.types

import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.Checkbox
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.core.RecordType

/** Choosing types, the same on a server, in Export and wherever else it is needed. */
@Composable
fun TypePicker(chosen: Set<RecordType>, onChange: (Set<RecordType>) -> Unit) {
    for ((category, types) in RecordType.entries.groupBy { it.category }.toSortedMap()) {
        Group(stringResource(category.label)) {
            types.forEachIndexed { index, type ->
                if (index > 0) Line()
                val isChosen = type in chosen
                Item(
                    stringResource(type.label),
                    modifier = Modifier.toggleable(isChosen, role = Role.Checkbox) {
                        onChange(if (it) chosen + type else chosen - type)
                    },
                    trailing = { Checkbox(isChosen, onCheckedChange = null) },
                )
            }
        }
    }
}

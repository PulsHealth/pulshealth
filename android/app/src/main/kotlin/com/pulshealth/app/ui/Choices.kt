package com.pulshealth.app.ui

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp

@Composable
fun SwitchItem(
    @StringRes title: Int,
    isOn: Boolean,
    enabled: Boolean = true,
    icon: (@Composable () -> Unit)? = null,
    onChange: (Boolean) -> Unit,
) = Row(
    Modifier.segment().toggleable(isOn, enabled, Role.Switch, onValueChange = onChange).fillMaxWidth().heightIn(min = 52.dp).padding(horizontal = 16.dp),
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
fun <T> MenuItem(@StringRes title: Int, all: List<T>, chosen: T, label: @Composable (T) -> String, onChange: (T) -> Unit) = Box {
    var open by rememberSaveable { mutableStateOf(false) }
    Item(stringResource(title), value = label(chosen), onClick = { open = true })
    Box(Modifier.align(Alignment.BottomEnd)) {
        DropdownMenu(open, { open = false }) {
            for (item in all) DropdownMenuItem({ Text(label(item)) }, { open = false; onChange(item) })
        }
    }
}

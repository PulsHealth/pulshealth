package com.pulshealth.app.types

import androidx.annotation.DrawableRes
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.pulshealth.app.R
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.RecordType
import com.pulshealth.sync.HealthConnectSource

/** The types this build and this phone can read, which are the ones to choose from. */
@Composable
fun rememberOfferedTypes(): List<RecordType> {
    val context = LocalContext.current
    return remember { HealthConnectSource.offered(context) }
}

/** A page of its own for choosing types, with quick choices in its menu. */
@Composable
fun TypesScreen(
    title: String,
    chosen: Set<RecordType>,
    onChange: (Set<RecordType>) -> Unit,
    onBack: () -> Unit,
    types: List<RecordType> = rememberOfferedTypes(),
    summary: @Composable (RecordType) -> String? = { null },
    trailing: (@Composable (RecordType) -> Unit)? = null,
) = Screen(title, onBack, actions = { QuickChoices(types, chosen, onChange) }) {
    TypePicker(chosen, onChange, types, summary, trailing)
}

/**
 * Choosing types, the same on a server, in Export and wherever else it is needed.
 * Categories open in place and a tap on a type chooses it, as in the iPhone app.
 *
 * [summary] is a line under the name of a chosen type, and [trailing] what is at
 * the end of its row.
 */
@Composable
fun ColumnScope.TypePicker(
    chosen: Set<RecordType>,
    onChange: (Set<RecordType>) -> Unit,
    types: List<RecordType> = rememberOfferedTypes(),
    summary: @Composable (RecordType) -> String? = { null },
    trailing: (@Composable (RecordType) -> Unit)? = null,
) {
    val search = rememberTextFieldState()
    var opened by rememberSaveable { mutableStateOf(emptyList<TypeCategory>()) }

    TextField(
        search,
        Modifier.fillMaxWidth(),
        placeholder = { Text(stringResource(R.string.types_search)) },
        leadingIcon = { Icon(painterResource(R.drawable.ic_search), null) },
        trailingIcon = if (search.text.isEmpty()) null else {
            { IconButton({ search.clearText() }) { Icon(painterResource(R.drawable.ic_close), stringResource(R.string.types_clear)) } }
        },
        lineLimits = TextFieldLineLimits.SingleLine,
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
        shape = CircleShape,
        colors = TextFieldDefaults.colors(
            focusedContainerColor = MaterialTheme.colorScheme.surfaceContainer,
            unfocusedContainerColor = MaterialTheme.colorScheme.surfaceContainer,
            focusedIndicatorColor = Color.Transparent,
            unfocusedIndicatorColor = Color.Transparent,
        ),
    )

    @Composable
    fun row(type: RecordType, showsCategory: Boolean) {
        val isChosen = type in chosen
        TypeRow(
            type,
            isChosen,
            detail = if (isChosen) summary(type) else if (showsCategory) stringResource(type.category.label) else null,
            onChange = { onChange(if (it) chosen + type else chosen - type) },
            trailing = if (isChosen) trailing else null,
        )
    }

    val text = search.text.trim().toString()
    if (text.isNotEmpty()) {
        val found = types.filter { type ->
            stringResource(type.label).contains(text, ignoreCase = true) ||
                stringResource(type.category.label).contains(text, ignoreCase = true)
        }
        if (found.isEmpty()) {
            Text(
                stringResource(R.string.types_none_found, text),
                Modifier.align(Alignment.CenterHorizontally).padding(top = 32.dp),
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        } else {
            Group {
                found.forEachIndexed { index, type ->
                    if (index > 0) RowLine()
                    row(type, showsCategory = true)
                }
            }
        }
        return
    }

    for ((category, members) in types.groupBy { it.category }.toSortedMap()) {
        val isOpen = category in opened
        val count = members.count { it in chosen }
        Group {
            CategoryRow(category, count, members.size, isOpen) {
                opened = if (isOpen) opened - category else opened + category
            }
            AnimatedVisibility(isOpen) {
                Column {
                    for (type in members) {
                        RowLine()
                        row(type, showsCategory = false)
                    }
                    RowLine()
                    val all = count == members.size
                    TextButton(
                        { onChange(if (all) chosen - members.toSet() else chosen + members) },
                        Modifier.padding(horizontal = 4.dp).heightIn(min = 48.dp),
                    ) { Text(stringResource(if (all) R.string.types_none else R.string.types_all)) }
                }
            }
        }
    }
}

/** The menu at the top of a page with a [TypePicker]. */
@Composable
fun QuickChoices(types: List<RecordType>, chosen: Set<RecordType>, onChange: (Set<RecordType>) -> Unit) {
    var open by remember { mutableStateOf(false) }

    @Composable
    fun choice(label: Int, enabled: Boolean = true, result: () -> Set<RecordType>) =
        DropdownMenuItem({ Text(stringResource(label)) }, { open = false; onChange(result()) }, enabled = enabled)

    IconButton({ open = true }) {
        Icon(painterResource(R.drawable.ic_more), stringResource(R.string.types_quick))
    }
    DropdownMenu(open, { open = false }) {
        choice(R.string.types_common_set) { chosen + types.filter { it in commonTypes } }
        choice(R.string.types_every) { chosen + types }
        choice(R.string.types_clear_all, enabled = types.any { it in chosen }) { chosen - types.toSet() }
    }
}

/** A category's or type's symbol on a soft square of its colour. */
@Composable
fun TypeIcon(@DrawableRes icon: Int, color: Color, modifier: Modifier = Modifier, size: Dp = 36.dp) = Box(
    modifier.size(size).background(color.copy(alpha = 0.18f), RoundedCornerShape(8.dp)),
    contentAlignment = Alignment.Center,
) {
    Icon(painterResource(icon), null, Modifier.size(size * 0.6f), tint = color)
}

@Composable
private fun CategoryRow(category: TypeCategory, chosen: Int, of: Int, isOpen: Boolean, onClick: () -> Unit) {
    val state = stringResource(if (isOpen) R.string.types_expanded else R.string.types_collapsed)
    val turn by animateFloatAsState(if (isOpen) 90f else 0f)
    Row(
        Modifier.clickable(onClick = onClick).semantics { stateDescription = state }
            .fillMaxWidth().heightIn(min = 60.dp).padding(horizontal = 16.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        TypeIcon(category.icon, category.color)
        Text(
            stringResource(category.label),
            Modifier.weight(1f),
            style = MaterialTheme.typography.bodyLarge,
            fontWeight = FontWeight.SemiBold,
        )
        if (chosen > 0) {
            Text(stringResource(R.string.types_chosen, chosen, of), color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Icon(
            painterResource(R.drawable.ic_chevron), null, Modifier.rotate(turn),
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun TypeRow(
    type: RecordType,
    isChosen: Boolean,
    detail: String?,
    onChange: (Boolean) -> Unit,
    trailing: (@Composable (RecordType) -> Unit)?,
) = Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
    Row(
        Modifier.weight(1f).toggleable(isChosen, role = Role.Checkbox, onValueChange = onChange)
            .heightIn(min = 56.dp).padding(horizontal = 16.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            painterResource(if (isChosen) R.drawable.ic_check_circle else R.drawable.ic_circle), null,
            tint = if (isChosen) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline,
        )
        TypeIcon(type.icon, type.category.color, size = 28.dp)
        Column(Modifier.weight(1f)) {
            Text(stringResource(type.label), style = MaterialTheme.typography.bodyLarge)
            if (detail != null) {
                Text(detail, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
    trailing?.invoke(type)
}

/** The line above a type, which starts where its name does. */
@Composable
private fun RowLine() = HorizontalDivider(Modifier.padding(start = 92.dp))

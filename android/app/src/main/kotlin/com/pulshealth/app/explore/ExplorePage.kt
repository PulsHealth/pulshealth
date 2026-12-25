package com.pulshealth.app.explore

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TextField
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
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
import androidx.compose.ui.unit.dp
import androidx.core.content.edit
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.pulshealth.app.R
import com.pulshealth.app.access.rememberHealthAccess
import com.pulshealth.app.types.TypeCategory
import com.pulshealth.app.types.TypeIcon
import com.pulshealth.app.types.rememberOfferedTypes
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Screen
import java.time.Instant
import kotlinx.coroutines.launch

enum class Sort(val label: Int) {
    DATA(R.string.explore_sort_data),
    NAME(R.string.explore_sort_name),
    RECENT(R.string.explore_sort_recent),
}

/** A type with the name it has on screen. */
private class NamedType(val type: ExploreType, val title: String)

@Composable
fun ExplorePage(model: ExploreModel, onOpen: (ExploreType) -> Unit) {
    val state by model.state.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    val refresh = { scope.launch { model.refresh() }; Unit }
    val ask = rememberHealthAccess(refresh)
    LifecycleResumeEffect(model) {
        refresh()
        onPauseOrDispose {}
    }

    // How the list looks is kept; nothing of what is in it.
    val saved = LocalContext.current.getSharedPreferences("explore", 0)
    var hideEmpty by remember { mutableStateOf(saved.getBoolean("hide-empty", false)) }
    var sort by remember {
        mutableStateOf(Sort.entries.find { it.name == saved.getString("sort", null) } ?: Sort.DATA)
    }
    var open by remember { mutableStateOf(saved.getStringSet("open", null).orEmpty().toSet()) }
    fun show(categories: Set<String>) {
        open = categories
        saved.edit { putStringSet("open", categories) }
    }
    var search by rememberSaveable { mutableStateOf("") }

    val offered = rememberOfferedTypes()
    val types = exploreTypes.filter { it.record in offered }
    val rows = types.map { NamedType(it, it.title()) }
    val missing = types.filterNot(state::allows).mapTo(HashSet()) { it.record }

    Screen(
        stringResource(R.string.tab_explore),
        actions = {
            Options(
                onExpand = { show(TypeCategory.entries.mapTo(HashSet()) { it.name }) },
                onCollapse = { show(emptySet()) },
                hideEmpty, { hideEmpty = it; saved.edit { putBoolean("hide-empty", it) } },
                sort, { sort = it; saved.edit { putString("sort", it.name) } },
            )
        },
    ) {
        when {
            state.granted == null && state.failed -> ChartCard(stringResource(R.string.explore_failed)) {
                Button(refresh, Modifier.fillMaxWidth().heightIn(min = 48.dp)) { Text(stringResource(R.string.explore_retry)) }
            }
            state.granted == null -> Box(Modifier.fillMaxWidth().padding(48.dp), Alignment.Center) { CircularProgressIndicator() }
            else -> {
                if (types.none(state::allows)) {
                    ChartCard(stringResource(R.string.explore_start), stringResource(R.string.explore_start_text)) {
                        Button({ ask(missing) }, Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
                            Text(stringResource(R.string.explore_allow))
                        }
                    }
                }
                Search(search) { search = it }
                val words = search.trim().split(' ').filter { it.isNotEmpty() }
                var any = false
                for (category in TypeCategory.entries) {
                    val name = stringResource(category.label)
                    val own = rows.filter { it.type.category == category }
                        .filter { row -> words.all { "$name ${row.title}".contains(it, ignoreCase = true) } }
                        .filter { !hideEmpty || state.latest(it.type) != null }
                        .sorted(sort, state)
                    if (own.isEmpty()) continue
                    any = true
                    CategoryCard(
                        category, own, types.count { it.category == category } == 1, state,
                        expanded = words.isNotEmpty() || category.name in open,
                        onToggle = { show(if (category.name in open) open - category.name else open + category.name) },
                        onOpen,
                    )
                }
                if (!any && words.isNotEmpty()) Quiet(stringResource(R.string.types_none_found, search.trim()), Modifier.padding(16.dp))
                if (missing.isNotEmpty() && types.any(state::allows) && words.isEmpty()) {
                    Group { Item(stringResource(R.string.explore_allow_more), onClick = { ask(missing) }) }
                }
            }
        }
    }
}

private fun List<NamedType>.sorted(sort: Sort, state: ExploreState): List<NamedType> = when (sort) {
    // The rest stays in the category's own order.
    Sort.DATA -> sortedBy { state.latest(it.type) == null }
    Sort.NAME -> sortedWith(compareBy(java.text.Collator.getInstance()) { it.title })
    Sort.RECENT -> sortedByDescending { state.latest(it.type) ?: Instant.MIN }
}

@Composable
private fun CategoryCard(
    category: TypeCategory,
    rows: List<NamedType>,
    /** The category has no other type, whatever is searched for or hidden. */
    alone: Boolean,
    state: ExploreState,
    expanded: Boolean,
    onToggle: () -> Unit,
    onOpen: (ExploreType) -> Unit,
) = Group {
    // Nothing to open first when the category is the type.
    val only = rows.singleOrNull()?.type?.takeIf { alone }
    val says = stringResource(if (expanded) R.string.types_expanded else R.string.types_collapsed)
    Row(
        Modifier.clickable(role = Role.Button, onClick = { if (only != null) onOpen(only) else onToggle() })
            .semantics { if (only == null) stateDescription = says }
            .fillMaxWidth().heightIn(min = 60.dp).padding(horizontal = 16.dp, vertical = 10.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        TypeIcon(category.icon, category.color)
        Text(stringResource(category.label), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
        if (only == null) Quiet(number(rows.size.toDouble())) else Newest(only, state)
        Icon(
            painterResource(R.drawable.ic_chevron), null, Modifier.rotate(if (expanded && only == null) 90f else 0f),
            MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
    AnimatedVisibility(expanded && only == null) {
        Column {
            for (row in rows) {
                HorizontalDivider(Modifier.padding(start = 64.dp), color = MaterialTheme.colorScheme.outlineVariant)
                TypeRow(row, category.color, state) { onOpen(row.type) }
            }
        }
    }
}

@Composable
private fun TypeRow(row: NamedType, color: Color, state: ExploreState, onClick: () -> Unit) = Row(
    Modifier.clickable(onClick = onClick).fillMaxWidth().heightIn(min = 52.dp).padding(horizontal = 16.dp, vertical = 8.dp),
    Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
) {
    val newest = state.latest(row.type)
    val quiet = MaterialTheme.colorScheme.onSurfaceVariant
    Box(Modifier.size(36.dp), Alignment.Center) {
        TypeIcon(row.type.icon, if (newest != null) color else quiet, size = 28.dp)
    }
    Text(
        row.title, Modifier.weight(1f), style = MaterialTheme.typography.bodyLarge,
        color = if (newest != null) MaterialTheme.colorScheme.onSurface else quiet,
    )
    Newest(row.type, state)
}

@Composable
private fun Newest(type: ExploreType, state: ExploreState) {
    val newest = state.latest(type)
    when {
        !state.allows(type) -> Quiet(stringResource(R.string.explore_no_access))
        newest != null -> Quiet(ago(newest))
        state.knows(type) -> Quiet(stringResource(R.string.explore_no_data))
    }
}

@Composable
private fun Search(text: String, onChange: (String) -> Unit) = TextField(
    text, onChange, Modifier.fillMaxWidth(),
    placeholder = { Text(stringResource(R.string.types_search)) },
    leadingIcon = { Icon(painterResource(R.drawable.ic_search), null) },
    trailingIcon = {
        if (text.isNotEmpty()) {
            IconButton({ onChange("") }) {
                Icon(painterResource(R.drawable.ic_close), stringResource(R.string.types_clear))
            }
        }
    },
    singleLine = true,
    shape = CircleShape,
    colors = OutlinedTextFieldDefaults.colors(
        focusedContainerColor = MaterialTheme.colorScheme.surfaceContainer,
        unfocusedContainerColor = MaterialTheme.colorScheme.surfaceContainer,
        focusedBorderColor = Color.Transparent,
        unfocusedBorderColor = Color.Transparent,
    ),
)

@Composable
private fun Options(
    onExpand: () -> Unit,
    onCollapse: () -> Unit,
    hideEmpty: Boolean,
    onHideEmpty: (Boolean) -> Unit,
    sort: Sort,
    onSort: (Sort) -> Unit,
) = Box {
    var open by remember { mutableStateOf(false) }
    IconButton({ open = true }) { Icon(painterResource(R.drawable.ic_more), stringResource(R.string.explore_options)) }
    DropdownMenu(open, { open = false }) {
        DropdownMenuItem({ Text(stringResource(R.string.explore_expand)) }, { onExpand(); open = false })
        DropdownMenuItem({ Text(stringResource(R.string.explore_collapse)) }, { onCollapse(); open = false })
        HorizontalDivider()
        DropdownMenuItem(
            { Text(stringResource(R.string.explore_hide_empty)) }, { onHideEmpty(!hideEmpty) },
            trailingIcon = { Switch(hideEmpty, null) },
        )
        HorizontalDivider()
        MenuTitle(stringResource(R.string.explore_sort))
        for (choice in Sort.entries) Choice(stringResource(choice.label), choice == sort) { onSort(choice); open = false }
    }
}

@Composable
fun MenuTitle(text: String) = Text(
    text, Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
    style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
)

@Composable
fun Choice(text: String, selected: Boolean, onClick: () -> Unit) =
    DropdownMenuItem({ Text(text) }, onClick, leadingIcon = { RadioButton(selected, null) })

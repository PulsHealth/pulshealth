package com.pulshealth.app.explore

import androidx.compose.ui.res.pluralStringResource
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.background
import androidx.compose.ui.draw.clip
import com.pulshealth.app.ui.segment
import com.pulshealth.app.ui.ShapeIcon
import com.pulshealth.app.ui.shape
import com.pulshealth.app.ui.tones
import com.pulshealth.app.ui.Tinted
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
import com.pulshealth.app.types.rememberOfferedTypes
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.MainButton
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
fun ExplorePage(model: ExploreModel, tiles: Boolean = false, onOpen: (ExploreType) -> Unit) {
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
                MainButton(stringResource(R.string.explore_retry), refresh)
            }
            state.granted == null -> Box(Modifier.fillMaxWidth().padding(48.dp), Alignment.Center) { CircularProgressIndicator() }
            else -> {
                if (types.none(state::allows)) {
                    ChartCard(stringResource(R.string.explore_start), stringResource(R.string.explore_start_text)) {
                        MainButton(stringResource(R.string.explore_allow), { ask(missing) })
                    }
                }
                Search(search) { search = it }
                val words = search.trim().split(' ').filter { it.isNotEmpty() }
                val shown = TypeCategory.entries.mapNotNull { category ->
                    val name = stringResource(category.label)
                    rows.filter { it.type.category == category }
                        .filter { row -> words.all { "$name ${row.title}".contains(it, ignoreCase = true) } }
                        .filter { !hideEmpty || state.latest(it.type) != null }
                        .sorted(sort, state).takeIf { it.isNotEmpty() }?.let { category to it }
                }
                val any = shown.isNotEmpty()
                val alone = { category: TypeCategory -> types.count { it.category == category } == 1 }
                val isOpen = { category: TypeCategory -> words.isNotEmpty() || category.name in open }
                val toggle = { category: TypeCategory -> show(if (category.name in open) open - category.name else open + category.name) }
                if (tiles) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        for (pair in shown.chunked(2)) {
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                for ((category, own) in pair) {
                                    CategoryTile(category, own, alone(category), state, isOpen(category), Modifier.weight(1f), { toggle(category) }, onOpen)
                                }
                                if (pair.size == 1) Box(Modifier.weight(1f))
                            }
                            for ((category, own) in pair) {
                                if (isOpen(category) && !alone(category)) Tinted(category.color) {
                                    Group { for (row in own) TypeRow(row, category, state) { onOpen(row.type) } }
                                }
                            }
                        }
                    }
                } else if (any) {
                    Group {
                        for ((category, own) in shown) {
                            CategoryRow(category, own, alone(category), state, isOpen(category), { toggle(category) }, onOpen)
                        }
                    }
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

/** A category as a piece of the list. Open, it and its types take on its colour. */
@Composable
private fun CategoryRow(
    category: TypeCategory,
    rows: List<NamedType>,
    /** The category has no other type, whatever is searched for or hidden. */
    alone: Boolean,
    state: ExploreState,
    expanded: Boolean,
    onToggle: () -> Unit,
    onOpen: (ExploreType) -> Unit,
) {
    // Nothing to open first when the category is the type.
    val only = rows.singleOrNull()?.type?.takeIf { alone }
    val isOpen = expanded && only == null
    val says = stringResource(if (expanded) R.string.types_expanded else R.string.types_collapsed)
    val row = @Composable {
        val tones = tones(category.color)
        Row(
            Modifier.segment().clickable(role = Role.Button, onClick = { if (only != null) onOpen(only) else onToggle() })
                .semantics { if (only == null) stateDescription = says }
                .fillMaxWidth().heightIn(min = 72.dp).padding(horizontal = 16.dp, vertical = 10.dp),
            Arrangement.spacedBy(16.dp), Alignment.CenterVertically,
        ) {
            ShapeIcon(category.icon, category.shape, if (isOpen) tones.ink else tones.ground, if (isOpen) tones.ground else tones.ink)
            Text(stringResource(category.label), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
            if (only == null) Quiet(number(rows.size.toDouble())) else Newest(only, state)
            Icon(
                painterResource(R.drawable.ic_chevron), null, Modifier.rotate(if (only != null) 0f else if (isOpen) -90f else 90f),
                MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
    if (isOpen) Tinted(category.color, row) else row()
    if (isOpen) Tinted(category.color) { for (own in rows) TypeRow(own, category, state) { onOpen(own.type) } }
}

/** The same as a tile in the category's colour. */
@Composable
private fun CategoryTile(
    category: TypeCategory, rows: List<NamedType>, alone: Boolean, state: ExploreState, expanded: Boolean,
    modifier: Modifier, onToggle: () -> Unit, onOpen: (ExploreType) -> Unit,
) = Tinted(category.color) {
    val only = rows.singleOrNull()?.type?.takeIf { alone }
    val isOpen = expanded && only == null
    val says = stringResource(if (expanded) R.string.types_expanded else R.string.types_collapsed)
    val colors = MaterialTheme.colorScheme
    Column(
        modifier.clip(RoundedCornerShape(28.dp)).background(colors.surfaceContainer)
            .clickable(role = Role.Button, onClick = { if (only != null) onOpen(only) else onToggle() })
            .semantics(mergeDescendants = true) { if (only == null) stateDescription = says }
            .heightIn(min = 128.dp).padding(16.dp),
        Arrangement.SpaceBetween,
    ) {
        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
            ShapeIcon(category.icon, category.shape, colors.primary, colors.onPrimary, size = 52.dp)
            Icon(painterResource(R.drawable.ic_chevron), null, Modifier.rotate(if (only != null) 0f else if (isOpen) -90f else 90f), colors.onSurfaceVariant)
        }
        Column(Modifier.padding(top = 16.dp)) {
            Text(stringResource(category.label), style = MaterialTheme.typography.titleLarge, color = colors.onSurface)
            if (only == null) Quiet(pluralStringResource(R.plurals.types, rows.size, rows.size)) else Newest(only, state)
        }
    }
}

@Composable
private fun TypeRow(row: NamedType, category: TypeCategory, state: ExploreState, onClick: () -> Unit) = Row(
    Modifier.segment().clickable(onClick = onClick).fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 16.dp, vertical = 8.dp),
    Arrangement.spacedBy(16.dp), Alignment.CenterVertically,
) {
    val newest = state.latest(row.type)
    val quiet = MaterialTheme.colorScheme.onSurfaceVariant
    Box(Modifier.size(48.dp, 28.dp), Alignment.Center) {
        Icon(painterResource(row.type.icon), null, Modifier.size(24.dp), if (newest != null) MaterialTheme.colorScheme.onSurface else quiet)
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

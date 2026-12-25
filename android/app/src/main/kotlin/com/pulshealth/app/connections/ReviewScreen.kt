package com.pulshealth.app.connections

import android.text.format.DateUtils
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.annotation.DrawableRes
import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.health.connect.client.contracts.ExerciseRouteRequestContract
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.access.PRIVACY_POLICY
import com.pulshealth.app.access.rememberHealthAccess
import com.pulshealth.app.export.Amount
import com.pulshealth.app.types.TypeIcon
import com.pulshealth.app.types.category
import com.pulshealth.app.types.icon
import com.pulshealth.app.types.label
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.MainButton
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.Link
import com.pulshealth.core.LinkRequest
import com.pulshealth.core.RecordType
import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.sync.SyncProblem
import com.pulshealth.sync.SyncState
import java.text.NumberFormat
import kotlinx.coroutines.launch

/** The one page between a link and anything that it does (`docs/setup-links.md`). */
@Composable
fun ReviewScreen(
    app: PulsHealthApp,
    state: SyncState,
    review: Review,
    onConnected: (Long) -> Unit,
    onClose: () -> Unit,
) {
    val once = review.link is Link.Once
    fun go() = if (once) review.send(app) else review.connect(app, onConnected)
    val askAccess = rememberHealthAccess(onAnswer = ::go)

    Screen(stringResource(R.string.request), onBack = onClose) {
        when (val phase = review.phase) {
            Review.Phase.Sent -> Sent(app, state, review, onClose)
            Review.Phase.Working if once -> {
                Text(
                    if (review.sent == 0) stringResource(R.string.copy_sending)
                    else pluralStringResource(R.plurals.copy_so_far, review.sent, number(review.sent)),
                    style = MaterialTheme.typography.titleLarge,
                )
                LinearProgressIndicator(Modifier.fillMaxWidth())
                Text(stringResource(R.string.copy_keep_open), color = MaterialTheme.colorScheme.onSurfaceVariant)
                FilledTonalButton(review::stop, Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
                    Text(stringResource(R.string.stop))
                }
            }
            else -> Asking(state, review, (phase as? Review.Phase.Failed)?.problem, busy = phase == Review.Phase.Working) {
                if (review.types.all { it.wire in state.access.types }) go() else askAccess(review.types)
            }
        }
    }
}

@Composable
private fun ColumnScope.Asking(
    state: SyncState,
    review: Review,
    problem: SyncProblem?,
    busy: Boolean,
    onContinue: () -> Unit,
) {
    val once = review.link is Link.Once
    val request = review.request
    var showsDetails by rememberSaveable { mutableStateOf(false) }

    Unverified(review.server)
    Text(
        when {
            request.name == null -> stringResource(if (once) R.string.copy_title else R.string.setup_title)
            else -> stringResource(if (once) R.string.copy_title_named else R.string.setup_title_named, request.name!!)
        },
        style = MaterialTheme.typography.headlineSmall,
    )
    request.message?.let { Text("“$it”", color = MaterialTheme.colorScheme.onSurfaceVariant) }
    for (notice in notices(state, review)) Text(notice)

    Group(stringResource(R.string.request_asks)) {
        if (request.all.isEmpty()) Item(stringResource(R.string.request_nothing))
        request.all.forEachIndexed { index, type ->
            if (index > 0) Line()
            TypeChoice(stringResource(type.label), type.icon, type.category.color, type in review.types, !busy, asked(request, type)) {
                review.types = if (it) review.types + type else review.types - type
            }
            if (type == RecordType.WORKOUT && request.maps && type in review.types) {
                Line()
                TypeChoice(stringResource(R.string.access_maps), R.drawable.ic_map, type.category.color, review.maps, !busy) { review.maps = it }
            }
        }
    }
    Group {
        val period = review.period
        when {
            !once -> {
                // One already connected keeps its own first day.
                val existing = existing(state, review)
                val from = if (existing != null) existing.from else review.from
                Item(
                    stringResource(R.string.starts_from),
                    value = if (from == null) stringResource(R.string.from_all) else day(from),
                )
            }
            period == null -> Item(stringResource(R.string.copy_not_over))
            else -> {
                Item(stringResource(R.string.first_day), value = day(period.first))
                Line()
                Item(stringResource(R.string.last_day), value = day(period.last))
            }
        }
    }

    Text(stringResource(R.string.agreement), Modifier.padding(top = 8.dp), style = MaterialTheme.typography.bodyMedium)
    TextButton({ showsDetails = true }, contentPadding = PaddingValues(0.dp)) { Text(stringResource(R.string.privacy_details)) }
    if (problem != null) Text(stringResource(explain(problem)), color = MaterialTheme.colorScheme.error)
    MainButton(
        stringResource(R.string.access_continue),
        onContinue,
        enabled = !busy && state.healthConnect && review.types.isNotEmpty() && (!once || review.period != null),
    )

    if (showsDetails) Details(once, new = once || existing(state, review) == null) { showsDetails = false }
}

/** "Every record, daily average": what is asked of one type, when it is more or other than its records. */
@Composable
private fun asked(request: LinkRequest, type: RecordType): String? = parts(
    records = type in request.types,
    values = request.aggregates.filter { it.type == type.wire }.map { it.function to it.unit },
)

@Composable
internal fun parts(records: Boolean, values: List<Pair<AggregateFunction, AggregateUnit>>): String? {
    if (values.isEmpty()) return null
    val names = values.distinct().map { (function, unit) ->
        Amount.entries.find { it.function == function && it.unit == unit }?.let { stringResource(it.label) } ?: "${function.wire} · ${unit.wire}"
    }
    return ((if (records) listOf(stringResource(R.string.file_every)) else emptyList()) + names).joinToString(", ")
}

/** Who would get the data. Anyone can write a link, and none is checked. */
@Composable
internal fun Unverified(server: String) = Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
    SelectionContainer { Text(server, style = MaterialTheme.typography.titleMedium) }
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(painterResource(R.drawable.ic_warning), null, tint = Color(0xFFFF9500))
        Text(stringResource(R.string.not_verified), style = MaterialTheme.typography.bodyMedium)
    }
}

@Composable
internal fun TypeChoice(
    title: String,
    @DrawableRes icon: Int,
    color: Color,
    on: Boolean,
    enabled: Boolean,
    detail: String? = null,
    onChange: (Boolean) -> Unit,
) = Item(
    title,
    Modifier.toggleable(on, enabled, Role.Switch, onValueChange = onChange),
    trailing = { Switch(on, onCheckedChange = null, Modifier.padding(end = 12.dp), enabled = enabled) },
    leading = { TypeIcon(icon, color, size = 28.dp) },
    detail = detail,
)

@Composable
private fun Details(once: Boolean, new: Boolean, onClose: () -> Unit) {
    val links = LocalUriHandler.current
    AlertDialog(
        onDismissRequest = onClose,
        title = { Text(stringResource(R.string.privacy_details)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(stringResource(R.string.details_straight))
                Text(stringResource(if (new) R.string.details_apps else R.string.details_apps_only))
                Text(stringResource(if (once) R.string.details_copy else R.string.details_stop))
            }
        },
        confirmButton = { TextButton(onClose) { Text(stringResource(R.string.done)) } },
        dismissButton = { TextButton({ links.openUri(PRIVACY_POLICY) }) { Text(stringResource(R.string.privacy_policy)) } },
    )
}

private fun existing(state: SyncState, review: Review) = state.servers.map { it.server }.find {
    review.link is Link.Setup && it.url == review.link.code.serverURL && it.userID == review.link.code.userID
}

@Composable
private fun notices(state: SyncState, review: Review): List<String> = buildList {
    val code = review.link.code
    if (review.link is Link.Once) {
        state.copies.find { it.url == code.serverURL && it.userID == code.userID }?.let {
            add(stringResource(R.string.copy_again, day(it.time)))
        }
    } else if (existing(state, review) != null) {
        add(stringResource(R.string.setup_existing))
    } else if (state.servers.any { it.server.url == code.serverURL }) {
        add(stringResource(R.string.setup_other_user))
    }
    val unavailable = review.request.unavailable
    if (unavailable > 0) add(pluralStringResource(R.plurals.request_left_out, unavailable, unavailable))
}

@Composable
private fun ColumnScope.Sent(app: PulsHealthApp, state: SyncState, review: Review, onClose: () -> Unit) {
    // Ends with the page, which the question about a map needs.
    val scope = rememberCoroutineScope()
    var asked by rememberSaveable { mutableStateOf<String?>(null) }
    val route = rememberLauncherForActivityResult(ExerciseRouteRequestContract()) { path ->
        val record = asked
        if (record != null && path != null) review.send(app, record, path)
    }

    Text(stringResource(R.string.copy_sent), style = MaterialTheme.typography.headlineSmall)
    Group {
        review.types.forEachIndexed { index, type ->
            if (index > 0) Line()
            Item(
                stringResource(type.label),
                value = if (type.wire in state.access.types) number(review.counts[type.wire] ?: 0)
                else stringResource(R.string.no_access),
            )
        }
        val waiting = review.waitingMaps
        if (waiting.isNotEmpty()) {
            Line()
            Item(
                stringResource(R.string.access_maps),
                value = pluralStringResource(R.plurals.maps_waiting, waiting.size, waiting.size),
                trailing = {
                    TextButton({
                        scope.launch {
                            val workout = app.exporter.mapToAsk(waiting)
                            asked = workout
                            route.launch(workout)
                        }
                    }) {
                        Text(stringResource(R.string.allow))
                    }
                },
            )
        }
    }
    val first = review.period?.first
    if (first != null && !state.access.history && first < System.currentTimeMillis() - 30 * DateUtils.DAY_IN_MILLIS) {
        Text(stringResource(R.string.copy_short))
    }
    MainButton(stringResource(R.string.done), onClose)
}

/** For the person with the phone, who rarely runs the server. */
@StringRes
private fun explain(problem: SyncProblem): Int = when (problem) {
    SyncProblem.WRONG_TOKEN, SyncProblem.WRONG_USER -> R.string.link_refused
    SyncProblem.UNREACHABLE, SyncProblem.BUSY -> R.string.link_unreachable
    else -> problem.text
}

@Composable
internal fun day(millis: Long): String = DateUtils.formatDateTime(
    LocalContext.current, millis, DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_SHOW_YEAR or DateUtils.FORMAT_ABBREV_MONTH,
)

private fun number(count: Int): String = NumberFormat.getIntegerInstance().format(count)

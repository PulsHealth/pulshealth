package com.pulshealth.app.requests

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.access.PRIVACY_POLICY
import com.pulshealth.app.access.rememberHealthAccess
import com.pulshealth.app.connections.TypeChoice
import com.pulshealth.app.connections.ago
import com.pulshealth.app.connections.allowButton
import com.pulshealth.app.connections.day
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
import com.pulshealth.core.Account
import com.pulshealth.core.RecordType
import com.pulshealth.core.ServerException
import com.pulshealth.core.sharing.SharedMetric
import com.pulshealth.core.sharing.SharedRequest
import com.pulshealth.sync.SharingState
import com.pulshealth.sync.Sharings
import com.pulshealth.sync.SyncState
import kotlinx.coroutines.launch

/** A request that the PulsHealth server collects, held by [com.pulshealth.app.connections.ConnectForm.sharing]. */
const val COLLECT = "connections/collect"
const val SHARING = "connections/sharing/{id}"

@Composable
fun SharingReviewScreen(app: PulsHealthApp, review: SharingReview, onJoined: (Long) -> Unit, onClose: () -> Unit) {
    LaunchedEffect(review) { if (review.request == null) review.read() }
    LaunchedEffect(review.joined) { review.joined?.let(onJoined) }
    val askAccess = rememberHealthAccess(onAnswer = review::join)
    val signIn = rememberSignIn(app, review::signedIn)
    SharingReviewPage(review, review.isSignedIn, onClose, signIn) {
        val allowed = app.sync.state.value.access.types
        if (review.types.all { it.wire in allowed }) review.join() else askAccess(review.types)
    }
}

@Composable
internal fun SharingReviewPage(
    review: SharingReview,
    isSignedIn: Boolean,
    onClose: () -> Unit,
    onSignIn: () -> Unit,
    onContinue: () -> Unit,
) {
    var showsDetails by rememberSaveable { mutableStateOf(false) }
    Screen(stringResource(R.string.request), onBack = onClose) {
        val request = review.request
        if (request == null) {
            val problem = review.problem ?: return@Screen CircularProgressIndicator()
            Text(stringResource(R.string.sharing_not_opened), style = MaterialTheme.typography.titleLarge)
            Text(problem.text ?: stringResource(problem.otherwise), color = MaterialTheme.colorScheme.onSurfaceVariant)
            MainButton(stringResource(R.string.join_try_again), review::read)
            return@Screen
        }
        request.name?.let { Text(it, style = MaterialTheme.typography.titleMedium) }
        Text(
            stringResource(
                when {
                    request.kind == "study" -> R.string.sharing_title_study
                    request.kind == "group" -> R.string.sharing_title_group
                    request.isOnce -> R.string.sharing_title_once
                    else -> R.string.sharing_title
                },
            ),
            style = MaterialTheme.typography.headlineSmall,
        )
        request.message?.let { Text("“$it”", color = MaterialTheme.colorScheme.onSurfaceVariant) }
        val earlier = review.earlier
        Group(stringResource(R.string.join_items)) {
            request.metrics.forEachIndexed { index, metric ->
                if (index > 0) Line()
                val detail = if (review.isAvailable(metric)) amount(metric) else stringResource(R.string.join_unavailable)
                SharedItem(metric, detail, review.isOn(metric).takeIf { !review.busy && earlier == null }) { review.set(metric, it) }
            }
        }
        Terms(request)
        Agreed(request)

        review.problem?.let { Text(it.text ?: stringResource(it.otherwise), color = MaterialTheme.colorScheme.error) }
        when {
            earlier?.isOver == true -> Text(stringResource(R.string.sharing_answered))
            !isSignedIn -> {
                Details { showsDetails = true }
                MainButton(stringResource(R.string.sharing_sign_in), onSignIn, enabled = !review.busy)
            }
            review.types.isEmpty() && request.metrics.none(review::isAvailable) -> Text(stringResource(R.string.sharing_nothing_here))
            else -> {
                Text(
                    request.name?.let { stringResource(R.string.sharing_agreement_named, it) } ?: stringResource(R.string.sharing_agreement),
                    Modifier.padding(top = 8.dp), style = MaterialTheme.typography.bodyMedium,
                )
                Details { showsDetails = true }
                val button = if (earlier == null) R.string.access_continue else R.string.sharing_move
                MainButton(stringResource(button), onContinue, enabled = !review.busy && review.types.isNotEmpty())
            }
        }
        if (showsDetails) SharingDetails(request) { showsDetails = false }
    }
}

@Composable
private fun Details(onClick: () -> Unit) =
    TextButton(onClick, contentPadding = PaddingValues(0.dp)) { Text(stringResource(R.string.privacy_details)) }

@Composable
private fun Terms(request: SharedRequest, start: Long? = request.startAt, end: Long? = request.endAt) = Group(stringResource(R.string.join_how)) {
    request.ownTitle?.let {
        Item(stringResource(R.string.request), value = it)
        Line()
    }
    Item(stringResource(R.string.join_often), value = stringResource(if (request.isOnce) R.string.sharing_once else R.string.sharing_ongoing))
    Line()
    if (start != null && end != null) {
        Item(stringResource(R.string.starts_from), value = day(start))
        Line()
        // The end itself is no longer part of it.
        Item(stringResource(R.string.join_ends), value = if (request.hasNoEnd) stringResource(R.string.sharing_no_end) else day(end - 1))
    } else {
        Item(stringResource(R.string.starts_from), value = pluralStringResource(R.plurals.sharing_days_ago, request.historyDays, request.historyDays))
        if (!request.isOnce) {
            Line()
            Item(stringResource(R.string.join_ends), value = pluralStringResource(R.plurals.sharing_days_on, request.durationDays, request.durationDays))
        }
    }
    Line()
    Item(stringResource(R.string.sharing_goes_to), value = stringResource(R.string.pulshealth_server))
    Line()
    Item(
        stringResource(R.string.sharing_kept),
        value = if (request.keepsForever) stringResource(R.string.sharing_kept_open)
        else pluralStringResource(R.plurals.sharing_kept_days, request.retentionDays, request.retentionDays),
    )
}

/** Their own words. The first lines stay on the page however long the text is. */
@Composable
private fun Agreed(request: SharedRequest) {
    var open by rememberSaveable { mutableStateOf(false) }
    Group(stringResource(R.string.sharing_agree_to)) {
        TextButton({ open = true }, Modifier.fillMaxWidth(), contentPadding = PaddingValues(16.dp)) {
            Text(
                request.consentText, Modifier.fillMaxWidth(), color = MaterialTheme.colorScheme.onSurface, style = MaterialTheme.typography.bodyMedium,
                maxLines = 4, overflow = TextOverflow.Ellipsis,
            )
        }
    }
    if (!open) return
    AlertDialog(
        onDismissRequest = { open = false },
        title = { Text(stringResource(R.string.sharing_agree_to)) },
        text = {
            SelectionContainer(Modifier.verticalScroll(rememberScrollState())) {
                Text(listOfNotNull(request.consentText, request.answersTo?.let { stringResource(R.string.sharing_contact, it) }).joinToString("\n\n"))
            }
        },
        confirmButton = { TextButton({ open = false }) { Text(stringResource(R.string.done)) } },
    )
}

@Composable
private fun SharingDetails(request: SharedRequest, onClose: () -> Unit) {
    val links = LocalUriHandler.current
    val asker = request.name ?: stringResource(R.string.sharing_whoever)
    AlertDialog(
        onDismissRequest = onClose,
        title = { Text(stringResource(R.string.privacy_details)) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(stringResource(R.string.sharing_details_author))
                Text(stringResource(if (request.isOnce) R.string.sharing_details_stored_once else R.string.sharing_details_stored, asker))
                Text(stringResource(R.string.sharing_details_code))
                Text(kept(request) + " " + stringResource(R.string.sharing_details_copies))
                if (request.metrics.any { it.isValue }) Text(stringResource(R.string.sharing_details_values))
            }
        },
        confirmButton = { TextButton(onClose) { Text(stringResource(R.string.done)) } },
        dismissButton = { TextButton({ links.openUri(PRIVACY_POLICY) }) { Text(stringResource(R.string.privacy_policy)) } },
    )
}

@Composable
private fun kept(request: SharedRequest) =
    if (request.keepsForever) stringResource(R.string.sharing_details_kept_open)
    else pluralStringResource(R.plurals.sharing_details_kept, request.retentionDays, request.retentionDays)

@Composable
private fun amount(metric: SharedMetric): String? {
    val series = metric.series().firstOrNull() ?: return null
    return Amount.entries.find { it.function == series.function && it.unit == series.unit }?.let { stringResource(it.label) }
}

@Composable
private fun SharedItem(metric: SharedMetric, detail: String?, on: Boolean? = null, onChange: (Boolean) -> Unit = {}) {
    val type = metric.source(RecordType.entries)
    // Android's name, unless the type holds more than what is asked for.
    val name = if (type != null && type.fields.count { !it.metric.related } == 1) stringResource(type.label) else appleName(metric.type)
    val icon = type?.icon ?: R.drawable.ic_favorite
    val color = type?.category?.color ?: MaterialTheme.colorScheme.onSurfaceVariant
    if (on != null) TypeChoice(name, icon, color, on, true, detail, onChange)
    else Item(name, detail = detail, leading = { TypeIcon(icon, color, size = 28.dp) })
}

private val word = Regex("(?<=[a-z0-9])(?=[A-Z])|(?<=[A-Z])(?=[A-Z][a-z])")

/** `HKQuantityTypeIdentifierBloodPressureSystolic` as "Blood pressure systolic". */
internal fun appleName(type: String): String =
    type.substringAfter("TypeIdentifier").removePrefix("Apple").replace("VO2Max", "VO₂ max").split(word)
        .mapIndexed { index, it -> if (index == 0 || it.length > 1 && it.all(Char::isUpperCase)) it else it.replaceFirstChar(Char::lowercase) }
        .joinToString(" ")

// After the answer

val SharingState.asker: String? get() = sharing.request.name

/** Where one answered request stands, in two words or so. */
@Composable
internal fun headline(state: SharingState): String {
    val sharing = state.sharing
    return stringResource(
        when {
            sharing.isOver -> if (sharing.enrollment.status == "complete") R.string.member_finished else R.string.sharing_stopped
            sharing.hasEnded(System.currentTimeMillis()) -> R.string.member_ended
            sharing.isPaused -> R.string.status_paused
            sharing.held -> R.string.sharing_held
            state.syncing -> R.string.status_syncing
            else -> R.string.member_active
        },
    )
}

@Composable
fun SharingScreen(app: PulsHealthApp, state: SyncState, sharing: SharingState, onBack: () -> Unit) {
    val id = sharing.id
    var problem by rememberSaveable { mutableStateOf(false) }
    fun sync() {
        app.scope.launch { app.sync.syncSharing(id) }
    }
    fun change(thenSync: Boolean, action: suspend Sharings.() -> Unit) {
        app.scope.launch {
            problem = try {
                app.sync.sharings.action()
                false
            } catch (_: ServerException) {
                true
            } catch (_: Account.Refused) {
                true
            } catch (_: Account.SignedOut) {
                app.account.session = null
                false
            }
            if (thenSync && !problem) app.sync.syncSharing(id)
        }
    }
    val askAccess = rememberHealthAccess(onAnswer = ::sync)
    val signIn = rememberSignIn(app) { done -> if (done) sync() else problem = true }
    SharingPage(
        state, sharing, app.account.session != null, problem,
        onAllow = { askAccess(sharing.sharing.types) }, onSignIn = signIn, onChange = ::change, onSync = ::sync, onBack = onBack,
    )
}

private enum class SharingQuestion { STOP, DELETE, DETAILS }

@Composable
internal fun SharingPage(
    state: SyncState,
    shared: SharingState,
    isSignedIn: Boolean,
    problem: Boolean,
    onAllow: () -> Unit,
    onSignIn: () -> Unit,
    onChange: (thenSync: Boolean, suspend Sharings.() -> Unit) -> Unit,
    onSync: () -> Unit,
    onBack: () -> Unit,
) {
    val id = shared.id
    val sharing = shared.sharing
    val request = sharing.request
    var question by rememberSaveable { mutableStateOf<SharingQuestion?>(null) }
    val close = { question = null }
    val title = shared.asker ?: stringResource(R.string.request)
    Screen(title, onBack) {
        Column {
            Text(headline(shared), style = MaterialTheme.typography.titleLarge)
            Text(
                sharing.lastSent?.let { stringResource(R.string.member_last_sent, ago(it)) } ?: stringResource(R.string.member_nothing_yet),
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        if (shared.syncing) LinearProgressIndicator(Modifier.fillMaxWidth())
        val active = !sharing.isOver && !sharing.hasEnded(System.currentTimeMillis())
        if (active && !sharing.isPaused && !sharing.held && sharing.problem != null) Text(stringResource(R.string.sharing_problem))

        val missing = sharing.types.filter { it.wire !in state.access.types }
        Group(stringResource(R.string.join_items)) {
            sharing.enrollment.metrics.forEachIndexed { index, metric ->
                if (index > 0) Line()
                val type = metric.source(RecordType.entries)
                SharedItem(
                    metric,
                    when {
                        type == null -> stringResource(R.string.join_unavailable)
                        active && type in missing -> stringResource(R.string.member_no_access)
                        else -> amount(metric)
                    },
                )
            }
        }
        if (active) Access(state, missing.isNotEmpty(), onAllow)
        Terms(request, sharing.enrollment.start, sharing.enrollment.end)
        Agreed(request)
        Group { Item(stringResource(R.string.privacy_details), onClick = { question = SharingQuestion.DETAILS }) }

        if (problem) Text(stringResource(R.string.member_no_change), color = MaterialTheme.colorScheme.error)
        if (active) {
            when {
                // Nothing can be changed, or even known, without the account that said yes.
                !isSignedIn && (sharing.held || sharing.isPaused) -> MainButton(stringResource(R.string.sharing_sign_in), onSignIn)
                sharing.isPaused -> MainButton(stringResource(R.string.resume), { onChange(true) { resume(id) } })
                sharing.held -> MainButton(stringResource(R.string.sharing_move), { onChange(true) { moveHere(id) } })
                else -> {
                    MainButton(stringResource(R.string.sync_now), onSync, enabled = !shared.syncing)
                    if (!request.isOnce) FilledTonalButton({ onChange(false) { pause(id) } }, tall) { Text(stringResource(R.string.pause)) }
                }
            }
            Danger(R.string.sharing_stop) { question = SharingQuestion.STOP }
        } else {
            when (sharing.enrollment.deletionStatus) {
                "requested" -> Text(stringResource(R.string.sharing_deletion_requested))
                "confirmed" -> Text(stringResource(R.string.sharing_deletion_confirmed))
                else -> if (isSignedIn) Danger(R.string.sharing_ask_deletion) { question = SharingQuestion.DELETE }
            }
            OutlinedButton({ onChange(false) { remove(id) } }, tall) { Text(stringResource(R.string.member_remove)) }
        }
    }

    val asker = request.name ?: stringResource(R.string.sharing_whoever)
    when (question) {
        SharingQuestion.DETAILS -> SharingDetails(request, close)
        SharingQuestion.STOP -> AlertDialog(
            onDismissRequest = close,
            title = { Text(stringResource(R.string.sharing_stop_title)) },
            text = { Text(stringResource(R.string.sharing_stop_why) + " " + kept(request)) },
            confirmButton = {
                Column {
                    TextButton({ close(); onChange(false) { stop(id, delete = false) } }) { Text(stringResource(R.string.sharing_stop)) }
                    TextButton({ close(); onChange(false) { stop(id, delete = true) } }) { Text(stringResource(R.string.sharing_stop_delete)) }
                }
            },
            dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } },
        )
        SharingQuestion.DELETE -> AlertDialog(
            onDismissRequest = close,
            title = { Text(stringResource(R.string.sharing_delete_title)) },
            text = { Text(stringResource(R.string.sharing_delete_why, asker)) },
            confirmButton = { TextButton({ close(); onChange(false) { stop(id, delete = true) } }) { Text(stringResource(R.string.sharing_ask_deletion)) } },
            dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } },
        )
        null -> Unit
    }
}

private val tall = Modifier.fillMaxWidth().heightIn(min = 52.dp)

@Composable
private fun ColumnScope.Danger(label: Int, onClick: () -> Unit) = OutlinedButton(
    onClick, tall, colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error),
) { Text(stringResource(label)) }

@Composable
private fun Access(state: SyncState, missing: Boolean, onAllow: () -> Unit) {
    if (!missing && state.access.background && state.access.history) return
    Group(stringResource(R.string.access)) {
        if (missing) Item(stringResource(R.string.allow_health), trailing = allowButton(onAllow))
        if (!state.access.background) Item(stringResource(R.string.access_background), trailing = allowButton(onAllow))
        if (!state.access.history) Item(stringResource(R.string.access_history), trailing = allowButton(onAllow))
    }
}

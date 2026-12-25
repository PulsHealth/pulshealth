package com.pulshealth.app.requests

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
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
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.health.connect.client.contracts.ExerciseRouteRequestContract
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.access.rememberHealthAccess
import com.pulshealth.app.connections.ago
import com.pulshealth.app.connections.allowButton
import com.pulshealth.app.connections.day
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.MainButton
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.RecordType
import com.pulshealth.core.ServerException
import com.pulshealth.core.member.MemberRefusal
import com.pulshealth.core.member.Membership
import com.pulshealth.sync.MemberState
import com.pulshealth.sync.Memberships
import com.pulshealth.sync.SyncState
import kotlinx.coroutines.launch

const val MEMBER = "connections/member/{id}"

/** Where one connection to a business stands, in two words or so. */
@Composable
internal fun headline(member: MemberState): String {
    val membership = member.membership
    return when {
        membership.phase == Membership.Phase.ENDED ->
            stringResource(if (membership.invitation.isOnce) R.string.member_finished else R.string.member_ended)
        membership.isPausedByPerson || membership.isPausedByBusiness -> stringResource(R.string.status_paused)
        membership.isWaiting -> stringResource(R.string.member_waiting)
        member.syncing -> stringResource(R.string.status_syncing)
        else -> stringResource(R.string.member_active)
    }
}

@Composable
fun MemberScreen(app: PulsHealthApp, state: SyncState, member: MemberState, onBack: () -> Unit) {
    val id = member.id
    var problem by rememberSaveable { mutableStateOf(false) }
    fun sync() {
        app.scope.launch { app.sync.syncMember(id) }
    }
    fun change(action: suspend Memberships.() -> Unit) {
        app.scope.launch {
            problem = try {
                app.sync.memberships.action()
                false
            } catch (_: ServerException) {
                true
            } catch (_: MemberRefusal) {
                true
            }
        }
    }

    val askAccess = rememberHealthAccess(onAnswer = ::sync)
    // Ends with the page, which the question about a map needs.
    val scope = rememberCoroutineScope()
    var askedRoute by rememberSaveable { mutableStateOf<String?>(null) }
    val route = rememberLauncherForActivityResult(ExerciseRouteRequestContract()) { path ->
        val record = askedRoute
        if (record != null && path != null) {
            change { send(id, record, path) }
            sync()
        }
    }
    MemberPage(
        state, member, problem,
        onAllow = { askAccess(member.membership.types) },
        onAllowMap = {
            scope.launch {
                val workout = app.exporter.mapToAsk(member.waitingRoutes)
                askedRoute = workout
                route.launch(workout)
            }
        },
        onChange = ::change, onSync = ::sync, onBack = onBack,
    )
}

private enum class Question { LEAVE, RESUME, DETAILS }

@Composable
internal fun MemberPage(
    state: SyncState,
    member: MemberState,
    problem: Boolean,
    onAllow: () -> Unit,
    onAllowMap: () -> Unit,
    onChange: (suspend Memberships.() -> Unit) -> Unit,
    onSync: () -> Unit,
    onBack: () -> Unit,
) {
    val id = member.id
    val membership = member.membership
    var question by rememberSaveable { mutableStateOf<Question?>(null) }
    val close = { question = null }

    Screen(membership.business, onBack) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Logo(membership.invitation.business)
            Column {
                Text(
                    when {
                        membership.isPausedByBusiness -> stringResource(R.string.member_paused_by, membership.business)
                        !membership.isPausedByPerson && membership.isWaiting -> stringResource(R.string.member_waiting_for, membership.business)
                        member.syncing && membership.lastSent == null -> stringResource(R.string.member_sending)
                        else -> headline(member)
                    },
                    style = MaterialTheme.typography.titleLarge,
                )
                Text(
                    membership.lastSent?.let { stringResource(R.string.member_last_sent, ago(it)) } ?: stringResource(R.string.member_nothing_yet),
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        if (member.syncing) LinearProgressIndicator(Modifier.fillMaxWidth())
        if (membership.serverError != null && !membership.isOver && !membership.isPausedByPerson) {
            Text(stringResource(R.string.member_server_problem, membership.business))
        }

        val missing = membership.types.filter { it.wire !in state.access.types }
        Group(stringResource(R.string.join_items)) {
            membership.items.forEachIndexed { index, item ->
                if (index > 0) Line()
                val on = membership.isOn(item)
                val detail = when {
                    !on -> stringResource(R.string.member_off)
                    !membership.isOver && !item.isRoutes && item.source(missing) != null -> stringResource(R.string.member_no_access)
                    else -> membership.sent[item.key]?.let { stringResource(R.string.member_last_sent, ago(it)) } ?: amount(item)
                }
                val alone = on && membership.items.count { membership.isOn(it) && !it.isRoutes } == 1 && !item.isRoutes
                AskedItem(item, RecordType.entries, on.takeIf { membership.canSwitch(item) && !alone }, detail) {
                    onChange { set(id, item, it) }
                }
            }
        }
        if (!membership.isOver) Access(state, member, missing.isNotEmpty(), onAllow, onAllowMap)

        Group {
            Item(stringResource(R.string.join_goes_to), value = membership.invitation.collection.server)
            Line()
            Item(stringResource(R.string.join_known), value = membership.knownAs)
            membership.email?.takeIf { it != membership.knownAs }?.let {
                Line()
                Item(stringResource(R.string.join_email_label), value = it)
            }
            membership.connection.endsAt?.let {
                Line()
                Item(stringResource(R.string.join_ends), value = day(it))
            }
            Line()
            Item(stringResource(R.string.privacy_details), onClick = { question = Question.DETAILS })
        }

        if (problem) Text(stringResource(R.string.member_no_change), color = MaterialTheme.colorScheme.error)
        val tall = Modifier.fillMaxWidth().heightIn(min = 52.dp)
        if (membership.isOver) {
            OutlinedButton({ onChange { remove(id) } }, tall) { Text(stringResource(R.string.member_remove)) }
        } else {
            if (membership.isPausedByPerson) {
                MainButton(stringResource(R.string.resume), { question = Question.RESUME })
            } else if (!membership.isPausedByBusiness && !membership.isWaiting) {
                MainButton(stringResource(R.string.sync_now), onSync, enabled = !member.syncing)
                FilledTonalButton({ onChange { pause(id) } }, tall) { Text(stringResource(R.string.pause)) }
            }
            OutlinedButton(
                { question = Question.LEAVE }, tall,
                colors = ButtonDefaults.outlinedButtonColors(contentColor = MaterialTheme.colorScheme.error),
            ) { Text(stringResource(R.string.member_leave)) }
        }
    }

    when (question) {
        Question.DETAILS -> MemberDetails(membership.invitation, close)
        Question.LEAVE -> AlertDialog(
            onDismissRequest = close,
            title = { Text(stringResource(R.string.member_leave_title, membership.business)) },
            text = { Text(stringResource(R.string.member_leave_why, membership.business)) },
            confirmButton = { TextButton({ close(); onChange { leave(id) } }) { Text(stringResource(R.string.member_leave)) } },
            dismissButton = { TextButton(close) { Text(stringResource(R.string.cancel)) } },
        )
        Question.RESUME -> {
            val resume = { skipping: Boolean ->
                close()
                onChange { resume(id, skipping) }
                onSync()
            }
            AlertDialog(
                onDismissRequest = close,
                title = { Text(stringResource(R.string.member_resume_title)) },
                confirmButton = { TextButton({ resume(false) }) { Text(stringResource(R.string.member_resume_send)) } },
                dismissButton = { TextButton({ resume(true) }) { Text(stringResource(R.string.member_resume_skip)) } },
            )
        }
        null -> Unit
    }
}

@Composable
private fun Access(state: SyncState, member: MemberState, missing: Boolean, onAllow: () -> Unit, onAllowMap: () -> Unit) {
    val maps = member.waitingRoutes.takeIf { member.membership.choice(System.currentTimeMillis()).maps }.orEmpty()
    if (!missing && state.access.background && state.access.history && maps.isEmpty()) return
    Group(stringResource(R.string.access)) {
        if (missing) Item(stringResource(R.string.allow_health), trailing = allowButton(onAllow))
        if (!state.access.background) Item(stringResource(R.string.access_background), trailing = allowButton(onAllow))
        if (!state.access.history) Item(stringResource(R.string.access_history), trailing = allowButton(onAllow))
        if (maps.isNotEmpty()) {
            Item(
                stringResource(R.string.access_maps), value = pluralStringResource(R.plurals.maps_waiting, maps.size, maps.size),
                trailing = allowButton(onAllowMap),
            )
        }
    }
}

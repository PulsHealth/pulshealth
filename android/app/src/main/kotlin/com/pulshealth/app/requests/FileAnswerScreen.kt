package com.pulshealth.app.requests

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.pulshealth.app.R
import com.pulshealth.app.access.PRIVACY_POLICY
import com.pulshealth.app.access.rememberHealthAccess
import com.pulshealth.app.connections.TypeChoice
import com.pulshealth.app.connections.Unverified
import com.pulshealth.app.connections.day
import com.pulshealth.app.export.Ending
import com.pulshealth.app.export.NotInTheFiles
import com.pulshealth.app.export.shareIntent
import com.pulshealth.app.types.TypeCategory
import com.pulshealth.app.types.category
import com.pulshealth.app.types.icon
import com.pulshealth.app.types.label
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.MainButton
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.RecordType
import java.net.URI
import java.text.NumberFormat

/** What a request for a file asks for, then the file being made, then what became of it (`docs/requests.md`). */
@Composable
fun FileAnswerScreen(answer: FileAnswer, onClose: () -> Unit) {
    val askAccess = rememberHealthAccess(onAnswer = answer::make)
    Screen(stringResource(R.string.request), onBack = onClose) {
        when (val phase = answer.phase) {
            FileAnswer.Phase.Asking -> Asking(answer) { answer.start(askAccess) }
            is FileAnswer.Phase.Making -> Working(
                if (phase.rows == 0L) stringResource(R.string.file_creating)
                else pluralStringResource(R.plurals.file_creating_rows, phase.rows.coerceAtMost(Int.MAX_VALUE.toLong()).toInt(), NumberFormat.getInstance().format(phase.rows)),
                answer::stop,
            )
            FileAnswer.Phase.Sending -> Working(stringResource(R.string.file_sending), answer::stop)
            is FileAnswer.Phase.Ready -> Ready(answer, phase, onClose)
            is FileAnswer.Phase.Sent -> {
                Outcome(R.string.copy_sent, good = true, detail = stringResource(R.string.file_sent, answer.host.orEmpty()))
                Group { SelectionContainer { Item(stringResource(R.string.file_receipt), value = phase.receipt) } }
                MainButton(stringResource(R.string.done), onClose)
            }
        }
    }
}

private val FileAnswer.host: String? get() = request.destination?.let { URI(it).host }

@Composable
private fun ColumnScope.Asking(answer: FileAnswer, onContinue: () -> Unit) {
    val request = answer.request
    var showsDetails by rememberSaveable { mutableStateOf(false) }
    answer.failure?.let { Ending(it) }
    answer.host?.let { Unverified(it) }
    Text(
        request.requester?.let { stringResource(R.string.file_title_named, it) } ?: stringResource(R.string.file_title),
        style = MaterialTheme.typography.headlineSmall,
    )
    request.purpose?.let { Text("“$it”", color = MaterialTheme.colorScheme.onSurfaceVariant) }
    if (request.unavailable > 0) Text(pluralStringResource(R.plurals.request_left_out, request.unavailable, request.unavailable))

    Group(stringResource(R.string.request_asks)) {
        RecordType.entries.filter { it in request.types }.forEachIndexed { index, type ->
            if (index > 0) Line()
            TypeChoice(stringResource(type.label), type.icon, type.category.color, type in answer.types, true, asked(answer, type)) {
                answer.types = if (it) answer.types + type else answer.types - type
            }
        }
    }
    Group {
        Item(stringResource(R.string.first_day), value = day(answer.period.first))
        Line()
        Item(stringResource(R.string.last_day), value = day(answer.period.last))
        if (request.destination == null) {
            Line()
            Item(stringResource(R.string.file_goes_to), value = stringResource(R.string.file_you_choose))
        }
    }
    if (request.destination != null) {
        Text(stringResource(R.string.agreement), Modifier.padding(top = 8.dp), style = MaterialTheme.typography.bodyMedium)
    }
    TextButton({ showsDetails = true }, contentPadding = PaddingValues(0.dp)) { Text(stringResource(R.string.privacy_details)) }
    MainButton(
        stringResource(if (request.destination == null) R.string.file_create else R.string.access_continue), onContinue,
        enabled = answer.types.isNotEmpty(),
    )
    if (showsDetails) Details(answer) { showsDetails = false }
}

/** "Every record, daily average": what is asked of one type, when it is more or other than its records. */
@Composable
private fun asked(answer: FileAnswer, type: RecordType): String? {
    val all = answer.request.types[type].orEmpty()
    val values = all.mapNotNull { item -> item.function?.let { it to item.unit } }.distinct()
    if (values.isEmpty()) return null
    val names = values.mapNotNull { (function, unit) ->
        com.pulshealth.app.export.Amount.entries.find { it.function == function && it.unit == unit }?.let { stringResource(it.label) }
            ?: "${function.wire} · ${unit.wire}"
    }
    return ((if (all.any { it.function == null }) listOf(stringResource(R.string.file_every)) else emptyList()) + names).joinToString(", ")
}

@Composable
private fun Details(answer: FileAnswer, onClose: () -> Unit) {
    val links = LocalUriHandler.current
    AlertDialog(
        onDismissRequest = onClose,
        title = { Text(stringResource(R.string.privacy_details)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                val to = answer.request.destination
                Text(if (to != null) stringResource(R.string.file_details_server, to) else stringResource(R.string.file_details_unchecked))
                answer.request.contact?.let { Text(stringResource(R.string.file_details_contact, it)) }
                Text(stringResource(R.string.file_details_kept))
                Text(stringResource(R.string.details_apps))
                Text(stringResource(R.string.file_details_after))
            }
        },
        confirmButton = { TextButton(onClose) { Text(stringResource(R.string.done)) } },
        dismissButton = { TextButton({ links.openUri(PRIVACY_POLICY) }) { Text(stringResource(R.string.privacy_policy)) } },
    )
}

@Composable
private fun Working(title: String, onStop: () -> Unit) {
    val view = LocalView.current
    DisposableEffect(view) {
        // Android lets no app read while the phone is locked.
        view.keepScreenOn = true
        onDispose { view.keepScreenOn = false }
    }
    Text(title, style = MaterialTheme.typography.titleLarge)
    LinearProgressIndicator(Modifier.fillMaxWidth())
    Text(stringResource(R.string.copy_keep_open), color = MaterialTheme.colorScheme.onSurfaceVariant)
    FilledTonalButton(onStop, Modifier.fillMaxWidth().heightIn(min = 52.dp)) { Text(stringResource(R.string.stop)) }
}

@Composable
private fun Ready(answer: FileAnswer, ready: FileAnswer.Phase.Ready, onClose: () -> Unit) {
    val context = LocalContext.current
    val result = ready.result
    val whole = result.isComplete && result.warnings.isEmpty()
    var shared by rememberSaveable { mutableStateOf(false) }
    Outcome(
        when {
            ready.failed -> R.string.file_not_confirmed
            whole -> R.string.file_ready
            else -> R.string.file_ready_missing
        },
        good = whole && !ready.failed,
        detail = if (ready.failed) stringResource(R.string.file_not_confirmed_why) else null,
    )
    if (answer.request.destination == null) {
        MainButton(stringResource(R.string.file_share), {
            answer.wasShared()
            shared = true
            context.startActivity(context.shareIntent(result.files))
        }, icon = R.drawable.ic_share)
    } else {
        MainButton(stringResource(if (ready.failed) R.string.file_try_again else R.string.file_send_anyway), answer::send)
    }
    OutlinedButton(if (shared) onClose else answer::delete, Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
        Text(stringResource(if (shared) R.string.done else R.string.file_delete))
    }
    NotInTheFiles(result)
}

@Composable
private fun Outcome(@StringRes title: Int, good: Boolean, detail: String? = null) = Column(
    Modifier.fillMaxWidth().padding(vertical = 12.dp),
    verticalArrangement = Arrangement.spacedBy(6.dp), horizontalAlignment = Alignment.CenterHorizontally,
) {
    Icon(
        painterResource(if (good) R.drawable.ic_check_circle else R.drawable.ic_warning), null, Modifier.size(56.dp),
        tint = if (good) TypeCategory.NUTRITION.color else TypeCategory.ACTIVITY.color,
    )
    Text(stringResource(title), style = MaterialTheme.typography.headlineSmall, textAlign = TextAlign.Center)
    if (detail != null) Text(detail, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
}

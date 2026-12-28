package com.pulshealth.app.requests

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.access.PRIVACY_POLICY
import com.pulshealth.app.access.rememberHealthAccess
import com.pulshealth.app.connections.TypeChoice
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
import com.pulshealth.core.RecordType
import com.pulshealth.core.member.Invitation
import java.net.URI
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import com.pulshealth.core.member.Item as Asked

/** An invitation held by [com.pulshealth.app.connections.ConnectForm.joining]. */
const val JOIN = "connections/join"

@Composable
fun JoinScreen(app: PulsHealthApp, joining: Joining, onJoined: (Long) -> Unit, onClose: () -> Unit) {
    LaunchedEffect(joining) { if (joining.invitation == null) joining.read() }
    LaunchedEffect(joining.joined) { joining.joined?.let(onJoined) }
    val askAccess = rememberHealthAccess(onAnswer = joining::join)
    JoinPages(joining, onClose) {
        val allowed = app.sync.state.value.access.types
        if (joining.types.all { it.wire in allowed }) joining.join() else askAccess(joining.types)
    }
}

/** One step back, or out of it. */
internal fun Joining.back(onClose: () -> Unit) = when (step) {
    Joining.Step.INVITATION -> onClose()
    Joining.Step.CONSENT -> step = Joining.Step.INVITATION
    Joining.Step.SHARE -> step = Joining.Step.CONSENT
    Joining.Step.IDENTITY -> step = if (invitation?.consentText == null) Joining.Step.INVITATION else Joining.Step.SHARE
}

@Composable
internal fun JoinPages(joining: Joining, onClose: () -> Unit, onContinue: () -> Unit) {
    val invitation = joining.invitation
    val title = if (joining.step == Joining.Step.CONSENT) R.string.join_consent else R.string.join_title
    Screen(stringResource(title), onBack = { if (!joining.busy) joining.back(onClose) }) {
        if (invitation == null) {
            val problem = joining.problem ?: return@Screen CircularProgressIndicator()
            Text(stringResource(R.string.join_not_opened), style = MaterialTheme.typography.titleLarge)
            Text(problem.text ?: stringResource(problem.otherwise), color = MaterialTheme.colorScheme.onSurfaceVariant)
            MainButton(stringResource(R.string.join_try_again), joining::read)
            return@Screen
        }
        val identify = {
            if (invitation.wantsCode && invitation.code != null) onContinue() else joining.step = Joining.Step.IDENTITY
        }
        when (joining.step) {
            Joining.Step.INVITATION -> {
                Header(invitation, invitation.collection.title)
                Items(joining, invitation)
                HowItWorks(invitation)
                if (invitation.consentText == null) {
                    Agreement(joining, invitation, identify)
                } else {
                    Failure(joining)
                    MainButton(
                        stringResource(R.string.join_read_consent), { joining.step = Joining.Step.CONSENT },
                        enabled = joining.types.isNotEmpty(),
                    )
                }
            }
            Joining.Step.CONSENT -> {
                SelectionContainer { Text(invitation.consentText.orEmpty()) }
                MainButton(stringResource(R.string.join_agree), { joining.step = Joining.Step.SHARE })
            }
            // Taking part and sharing health data are two answers.
            Joining.Step.SHARE -> {
                Header(invitation, stringResource(R.string.join_share_title, invitation.business.name))
                Group(stringResource(R.string.join_items)) {
                    joining.selection.forEachIndexed { index, item ->
                        if (index > 0) Line()
                        AskedItem(item, joining.offered, detail = amount(item))
                    }
                }
                Agreement(joining, invitation, identify)
            }
            Joining.Step.IDENTITY -> Identity(joining, invitation, onContinue)
        }
    }
}

@Composable
private fun Failure(joining: Joining) {
    joining.problem?.let { Text(it.text ?: stringResource(it.otherwise), color = MaterialTheme.colorScheme.error) }
}

@Composable
private fun Header(invitation: Invitation, title: String) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        Logo(invitation.business)
        Column {
            Text(invitation.business.name, style = MaterialTheme.typography.titleMedium)
            if (invitation.business.verified) {
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(painterResource(R.drawable.ic_check_circle), null, Modifier.size(16.dp), MaterialTheme.colorScheme.primary)
                    val study = invitation.collection.ethicsRef != null
                    Text(
                        stringResource(if (study) R.string.join_verified else R.string.join_verified_business),
                        style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.primary,
                    )
                }
            }
        }
    }
    Text(title, style = MaterialTheme.typography.headlineSmall)
}

/** The business's logo from PulsHealth, or its first letter until there is one. */
@Composable
internal fun Logo(business: Invitation.Business) {
    val logo by produceState<Bitmap?>(null, business.logo) {
        val address = business.logo ?: return@produceState
        value = withContext(Dispatchers.IO) {
            runCatching { URI(address).toURL().openStream().use(BitmapFactory::decodeStream) }.getOrNull()
        }
    }
    val shape = Modifier.size(52.dp).clip(RoundedCornerShape(14.dp))
    val image = logo
    if (image != null) {
        Image(image.asImageBitmap(), null, shape)
    } else {
        Box(shape.background(MaterialTheme.colorScheme.primary).clearAndSetSemantics {}, Alignment.Center) {
            Text(
                business.name.take(1).uppercase(), color = MaterialTheme.colorScheme.onPrimary,
                style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold,
            )
        }
    }
}

/** How much of it goes, when that is not simply every record. */
@Composable
internal fun amount(item: Asked): String? {
    val series = item.series(item.source(RecordType.entries) ?: return null).firstOrNull() ?: return null
    return Amount.entries.find { it.function == series.function && it.unit == series.unit }?.let { stringResource(it.label) }
}

/** An item as the business calls it, unless Android has one type for several of Apple's. */
@Composable
internal fun AskedItem(
    item: Asked,
    offered: Collection<RecordType>,
    on: Boolean? = null,
    detail: String? = null,
    onChange: (Boolean) -> Unit = {},
) {
    val type = item.source(offered)
    val several = type != null && !item.isRoutes && type.fields.any { item.holds(it) && it.metric.apple.size > 1 }
    val name = if (several) stringResource(type.label) else item.name
    val icon = if (item.isRoutes) R.drawable.ic_map else type?.icon ?: R.drawable.ic_favorite
    val color = type?.category?.color ?: MaterialTheme.colorScheme.onSurfaceVariant
    if (on != null) TypeChoice(name, icon, color, on, true, detail, onChange)
    else Item(name, detail = detail, leading = { TypeIcon(icon, color, size = 28.dp) })
}

@Composable
private fun Items(joining: Joining, invitation: Invitation) = Group(stringResource(R.string.join_items)) {
    invitation.collection.items.forEachIndexed { index, item ->
        if (index > 0) Line()
        val detail = if (joining.isAvailable(item)) amount(item) else stringResource(R.string.join_unavailable)
        AskedItem(item, joining.offered, joining.isOn(item).takeIf { !joining.busy }, detail) { joining.set(item, it) }
    }
}

@Composable
private fun HowItWorks(invitation: Invitation) = Group(stringResource(R.string.join_how)) {
    val collection = invitation.collection
    if (invitation.isOnce) {
        Item(stringResource(R.string.join_often), value = stringResource(R.string.join_once))
        Line()
    }
    Item(stringResource(R.string.join_goes_to), value = collection.server)
    Line()
    // What joining confirms, so it stays on the page itself.
    Item(stringResource(R.string.join_age), value = stringResource(R.string.join_adult))
    Line()
    Item(stringResource(R.string.starts_from), value = collection.historyStart?.let { day(it) } ?: stringResource(R.string.join_first))
    if (!invitation.isOnce) {
        Line()
        Item(stringResource(R.string.join_ends), value = collection.endsAt?.let { day(it) } ?: stringResource(R.string.join_ends_leaving))
    }
    collection.ethicsRef?.let {
        Line()
        Item(stringResource(R.string.join_ethics), value = it)
    }
    invitation.code?.let {
        Line()
        Item(stringResource(R.string.join_known), value = it)
    }
}

@Composable
private fun ColumnScope.Agreement(joining: Joining, invitation: Invitation, onContinue: () -> Unit) {
    var showsDetails by rememberSaveable { mutableStateOf(false) }
    Text(
        stringResource(R.string.join_agreement, invitation.business.name), Modifier.padding(top = 8.dp),
        style = MaterialTheme.typography.bodyMedium,
    )
    TextButton({ showsDetails = true }, contentPadding = PaddingValues(0.dp)) { Text(stringResource(R.string.privacy_details)) }
    Failure(joining)
    MainButton(stringResource(R.string.access_continue), onContinue, enabled = !joining.busy && joining.types.isNotEmpty())
    if (showsDetails) MemberDetails(invitation) { showsDetails = false }
}

@Composable
internal fun MemberDetails(invitation: Invitation, onClose: () -> Unit) {
    val links = LocalUriHandler.current
    val business = invitation.business.name
    val known = stringResource(
        when {
            invitation.wantsCode -> R.string.join_by_code
            invitation.wantsEmail -> if (invitation.wantsName) R.string.join_by_both else R.string.join_by_email
            invitation.asksName == true -> R.string.join_by_name
            else -> R.string.join_by_either
        },
    )
    AlertDialog(
        onDismissRequest = onClose,
        title = { Text(stringResource(R.string.privacy_details)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(stringResource(R.string.join_details_straight, business, invitation.collection.server))
                Text(stringResource(R.string.join_details_kept, business, known))
                Text(stringResource(R.string.details_apps_only))
                Text(stringResource(if (invitation.isOnce) R.string.join_details_once else R.string.join_details_leave, business))
                invitation.business.notice?.let { notice ->
                    TextButton({ links.openUri(notice) }, contentPadding = PaddingValues(0.dp)) {
                        Text(stringResource(R.string.join_notice, business))
                    }
                }
            }
        },
        confirmButton = { TextButton(onClose) { Text(stringResource(R.string.done)) } },
        dismissButton = { TextButton({ links.openUri(PRIVACY_POLICY) }) { Text(stringResource(R.string.privacy_policy)) } },
    )
}

@Composable
private fun Identity(joining: Joining, invitation: Invitation, onContinue: () -> Unit) {
    val business = invitation.business.name
    Text(
        if (invitation.wantsCode) stringResource(R.string.join_code_title) else stringResource(R.string.join_who, business),
        style = MaterialTheme.typography.headlineSmall,
    )
    Text(
        if (invitation.wantsCode) stringResource(R.string.join_code_why, business) else stringResource(R.string.join_who_why),
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
    if (invitation.wantsCode || invitation.wantsName) {
        val label = when {
            invitation.wantsCode -> R.string.join_code
            invitation.asksName == true || invitation.wantsEmail -> R.string.join_name
            else -> R.string.join_name_or_email
        }
        val capitals = if (invitation.wantsCode) KeyboardCapitalization.Characters else KeyboardCapitalization.Words
        Line(joining.knownAs, label, joining.busy, KeyboardOptions(capitals, autoCorrectEnabled = false))
    }
    if (invitation.wantsEmail) {
        Line(joining.email, R.string.join_email_label, joining.busy, KeyboardOptions(keyboardType = KeyboardType.Email))
    }
    Failure(joining)
    MainButton(stringResource(R.string.access_continue), onContinue, enabled = !joining.busy && joining.isIdentified)
}

@Composable
private fun Line(state: TextFieldState, label: Int, busy: Boolean, keyboard: KeyboardOptions) = OutlinedTextField(
    state, Modifier.fillMaxWidth(), enabled = !busy, label = { Text(stringResource(label)) },
    lineLimits = TextFieldLineLimits.SingleLine, keyboardOptions = keyboard,
)

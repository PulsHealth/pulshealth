package com.pulshealth.app.connections

import android.content.ClipboardManager
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedSecureTextField
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.pulshealth.app.BuildConfig
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.types.commonTypes
import com.pulshealth.app.types.label
import com.pulshealth.app.types.rememberOfferedTypes
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.MainButton
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.Link
import com.pulshealth.core.PairingCode
import com.pulshealth.core.ServerAddress
import com.pulshealth.core.SyncReason
import com.pulshealth.sync.HealthConnectSource
import com.pulshealth.sync.Server
import com.pulshealth.sync.SyncController
import java.net.URI
import kotlinx.coroutines.launch

/** The one user of a server that has no others, in every PulsHealth server and app. */
private const val DEFAULT_USER = "5ea4d000-0000-4000-8000-000000000001"

/**
 * The form, which outlives a turned phone or a switch to dark. It is never saved
 * with the screen, because Android would write the token to disk.
 */
class ConnectForm : ViewModel() {
    val address = TextFieldState()
    val token = TextFieldState()
    val user = TextFieldState(DEFAULT_USER)
    var error by mutableStateOf<Int?>(null)
        private set
    var connecting by mutableStateOf(false)
        private set

    /** The form holds a code from signing in to the PulsHealth server. */
    var signedIn by mutableStateOf(false)
        private set
    private var signingIn = false
    val host: String get() = URI(address.text.toString()).host.orEmpty()

    /** The person changes a server that is there already, by a new token for the same address. */
    fun edit(server: Server) {
        clear()
        address.setTextAndPlaceCursorAtEnd(server.url)
        user.setTextAndPlaceCursorAtEnd(server.userID)
    }

    fun startSignIn() {
        signingIn = true
        error = null
    }

    fun noBrowser() {
        error = R.string.no_browser
    }

    /** The person left the page. A code for a server that isn't connected is of no use. */
    fun forgetSignIn() {
        signingIn = false
        if (signedIn) clear()
        error = null
    }

    /**
     * Reads a link and says which page shows it. A pairing code fills in the
     * form; the other two are reviewed first, whichever way they came.
     */
    fun open(app: PulsHealthApp, text: String): String? = when (
        val result = Link.parse(text, BuildConfig.PLAIN_HTTP, HealthConnectSource.offered(app))
    ) {
        is Link.Result.Valid -> {
            error = null
            when (val link = result.link) {
                is Link.Pair -> {
                    address.setTextAndPlaceCursorAtEnd(link.code.serverURL)
                    token.setTextAndPlaceCursorAtEnd(link.code.token)
                    user.setTextAndPlaceCursorAtEnd(link.code.userID)
                    // Only an answer to signing in is called the PulsHealth server.
                    // Any other link shows the address and user it came with.
                    signedIn = signingIn && PulsHealthServer.runs(link.code.serverURL)
                    signingIn = false
                    if (signedIn) PULSHEALTH_SERVER else YOUR_SERVER
                }
                is Link.Setup, is Link.Once -> {
                    review?.stop()
                    review = Review(link)
                    REQUEST
                }
            }
        }
        is Link.Result.Invalid -> {
            error = message(result.failure)
            null
        }
    }

    /** The setup or one-time link on screen. */
    var review by mutableStateOf<Review?>(null)

    fun forgetError() {
        error = null
    }

    private fun clear() {
        address.clearText()
        token.clearText()
        user.setTextAndPlaceCursorAtEnd(DEFAULT_USER)
        signedIn = false
        error = null
    }

    fun connect(app: PulsHealthApp, onConnected: (Long) -> Unit) {
        val url = when (val result = ServerAddress.validate(address.text.toString(), BuildConfig.PLAIN_HTTP)) {
            is ServerAddress.Result.Valid -> result.url
            is ServerAddress.Result.Invalid -> {
                error = message(result.reason)
                return
            }
        }
        val userID = PairingCode.parseUser(user.text.trim().toString())
        if (userID == null) {
            error = R.string.connect_bad_user
            return
        }
        error = null
        connecting = true
        val name = if (signedIn) app.getString(R.string.pulshealth_server) else null
        viewModelScope.launch {
            val code = PairingCode(url, token.text.trim().toString(), userID)
            // A server that is there already keeps what it gets.
            val known = app.sync.state.value.servers.map { it.server }.find { it.url == url && it.userID == userID }
            val types = known?.types ?: HealthConnectSource.offered(app).filterTo(LinkedHashSet()) { it in commonTypes }
            val result = app.sync.connect(code, types, known?.maps ?: true, from = null)
            connecting = false
            when (result) {
                is SyncController.Connection.Failed -> error = result.problem.text
                is SyncController.Connection.Made -> {
                    clear()
                    if (name != null) app.sync.update(result.server) { it.copy(name = it.name ?: name) }
                    onConnected(result.server)
                    if (app.sync.state.value.access.types.isNotEmpty()) {
                        app.scope.launch { app.sync.sync(SyncReason.MANUAL, only = result.server) }
                    }
                }
            }
        }
    }
}

@Composable
fun ConnectScreen(
    app: PulsHealthApp,
    form: ConnectForm,
    onBack: () -> Unit,
    onScan: () -> Unit,
    onLink: (String) -> Unit,
    onConnected: (Long) -> Unit,
) {
    val clipboard = rememberClipboardText()
    Screen(stringResource(R.string.connect_title), onBack) {
        if (LocalContext.current.hasCamera()) {
            FilledTonalButton(onScan, Modifier.fillMaxWidth().heightIn(min = 52.dp)) { Text(stringResource(R.string.scan_pairing)) }
        }
        FilledTonalButton(
            onClick = { form.open(app, clipboard())?.takeIf { it != YOUR_SERVER }?.let(onLink) },
            Modifier.fillMaxWidth().heightIn(min = 52.dp),
        ) { Text(stringResource(R.string.connect_paste)) }
        Text(
            stringResource(R.string.connect_or),
            Modifier.align(Alignment.CenterHorizontally),
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Group {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Field(R.string.connect_address, form.address, KeyboardType.Uri)
                OutlinedSecureTextField(
                    form.token, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.connect_token)) },
                )
                Field(R.string.connect_user, form.user, KeyboardType.Ascii)
            }
        }
        Group { FirstTypes() }
        form.error?.let { Text(stringResource(it), color = MaterialTheme.colorScheme.error) }
        ConnectButton(app, form, onConnected)
    }
}

@Composable
internal fun ConnectButton(app: PulsHealthApp, form: ConnectForm, onConnected: (Long) -> Unit) = MainButton(
    stringResource(if (form.connecting) R.string.connect_connecting else R.string.connect_button),
    { form.connect(app, onConnected) },
    enabled = !form.connecting && form.address.text.isNotBlank() && form.token.text.isNotBlank(),
)

/** What a new server gets until the person chooses, because sending can start with Connect. */
@Composable
internal fun FirstTypes() {
    var open by rememberSaveable { mutableStateOf(false) }
    val types = rememberOfferedTypes().filter { it in commonTypes }
    Item(
        stringResource(R.string.raw_samples),
        value = pluralStringResource(R.plurals.types, types.size, types.size),
        onClick = { open = true },
    )
    if (!open) return
    AlertDialog(
        onDismissRequest = { open = false },
        title = { Text(stringResource(R.string.raw_samples)) },
        text = { Text(types.map { stringResource(it.label) }.joinToString(", ")) },
        confirmButton = { TextButton({ open = false }) { Text(stringResource(R.string.done)) } },
    )
}

/** Reads the clipboard when it is called, which Android shows to the person. */
@Composable
internal fun rememberClipboardText(): () -> String {
    val context = LocalContext.current
    return {
        val clip = context.getSystemService(ClipboardManager::class.java).primaryClip
        clip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(context)?.toString().orEmpty()
    }
}

@Composable
private fun Field(label: Int, state: TextFieldState, keyboard: KeyboardType) = OutlinedTextField(
    state,
    Modifier.fillMaxWidth(),
    label = { Text(stringResource(label)) },
    lineLimits = TextFieldLineLimits.SingleLine,
    keyboardOptions = KeyboardOptions(keyboardType = keyboard, autoCorrectEnabled = false),
)

private fun message(failure: Link.Failure): Int = when (failure) {
    Link.Failure.NOT_A_LINK -> R.string.connect_nothing
    Link.Failure.INCOMPLETE -> R.string.connect_incomplete
    Link.Failure.BAD_ADDRESS -> R.string.connect_bad_address
    Link.Failure.NOT_ENCRYPTED -> R.string.connect_not_encrypted
    Link.Failure.BAD_USER -> R.string.connect_bad_user
}

private fun message(reason: ServerAddress.Reason): Int = when (reason) {
    ServerAddress.Reason.NOT_ENCRYPTED -> R.string.connect_not_encrypted
    ServerAddress.Reason.HAS_PASSWORD -> R.string.connect_has_password
    else -> R.string.connect_bad_address
}

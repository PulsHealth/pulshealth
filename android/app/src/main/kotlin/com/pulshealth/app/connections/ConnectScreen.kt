package com.pulshealth.app.connections

import android.app.Application
import android.content.ClipboardManager
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedSecureTextField
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.pulshealth.app.BuildConfig
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.types.commonTypes
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.Link
import com.pulshealth.core.PairingCode
import com.pulshealth.core.ServerAddress
import com.pulshealth.core.SyncReason
import com.pulshealth.sync.HealthConnectSource
import com.pulshealth.sync.SyncController
import kotlinx.coroutines.launch

/** The one user of a server that has no others, in every PulsHealth server and app. */
private const val DEFAULT_USER = "5ea4d000-0000-4000-8000-000000000001"

/**
 * The form, which outlives a turned phone or a switch to dark. It is never saved
 * with the screen, because Android would write the token to disk.
 */
class ConnectForm(app: Application) : AndroidViewModel(app) {
    private val offered by lazy { HealthConnectSource.offered(app) }

    val address = TextFieldState()
    val token = TextFieldState()
    val user = TextFieldState(DEFAULT_USER)
    var error by mutableStateOf<Int?>(null)
        private set
    var connecting by mutableStateOf(false)
        private set

    /**
     * Reads a link and says which page shows it. A pairing code fills in the
     * form; the other two are reviewed first, whichever way they came.
     */
    fun open(text: String): String? = when (val result = Link.parse(text, BuildConfig.PLAIN_HTTP)) {
        is Link.Result.Valid -> {
            error = null
            when (val link = result.link) {
                is Link.Pair -> {
                    address.setTextAndPlaceCursorAtEnd(link.code.serverURL)
                    token.setTextAndPlaceCursorAtEnd(link.code.token)
                    user.setTextAndPlaceCursorAtEnd(link.code.userID)
                    YOUR_SERVER
                }
                is Link.Setup, is Link.Once -> {
                    review?.stop()
                    review = Review(link, offered)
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
        viewModelScope.launch {
            val code = PairingCode(url, token.text.trim().toString(), userID)
            val types = offered.filterTo(LinkedHashSet()) { it in commonTypes }
            val result = app.sync.connect(code, types, maps = true, from = null)
            connecting = false
            when (result) {
                is SyncController.Connection.Failed -> error = result.problem.text
                is SyncController.Connection.Made -> {
                    clear()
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
    onLink: (String) -> Unit,
    onConnected: (Long) -> Unit,
) {
    val clipboard = rememberClipboardText()
    Screen(stringResource(R.string.connect_title), onBack) {
        FilledTonalButton(
            onClick = { form.open(clipboard())?.takeIf { it != YOUR_SERVER }?.let(onLink) },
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
        form.error?.let { Text(stringResource(it), color = MaterialTheme.colorScheme.error) }
        Button(
            { form.connect(app, onConnected) },
            Modifier.fillMaxWidth().heightIn(min = 52.dp),
            enabled = !form.connecting && form.address.text.isNotBlank() && form.token.text.isNotBlank(),
        ) {
            if (form.connecting) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
            else Text(stringResource(R.string.connect_button))
        }
    }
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

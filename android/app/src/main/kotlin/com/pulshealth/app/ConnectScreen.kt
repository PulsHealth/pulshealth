package com.pulshealth.app

import android.content.ClipboardManager
import androidx.activity.compose.BackHandler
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
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.pulshealth.core.PairingCode
import com.pulshealth.core.ServerAddress
import com.pulshealth.core.SyncReason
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

    /** A pairing link was tapped while the app already has a server. */
    var isOpen by mutableStateOf(false)
        private set

    fun open(link: String) {
        isOpen = true
        fill(link)
    }

    fun fill(text: String) {
        when (val result = PairingCode.parse(text)) {
            is PairingCode.Result.Valid -> {
                address.setTextAndPlaceCursorAtEnd(result.code.serverURL)
                token.setTextAndPlaceCursorAtEnd(result.code.token)
                user.setTextAndPlaceCursorAtEnd(result.code.userID)
                error = null
            }
            is PairingCode.Result.Invalid -> error = message(result.failure)
        }
    }

    fun close() {
        isOpen = false
        address.clearText()
        token.clearText()
        user.setTextAndPlaceCursorAtEnd(DEFAULT_USER)
        error = null
    }

    fun connect(app: PulsHealthApp) {
        val url = when (val result = ServerAddress.validate(address.text.toString())) {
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
            val problem = app.sync.connect(PairingCode(url, token.text.trim().toString(), userID))
            connecting = false
            if (problem != null) {
                error = problem.text
                return@launch
            }
            close()
            if (app.sync.state.value.access.types.isNotEmpty()) {
                app.scope.launch { app.sync.sync(SyncReason.MANUAL) }
            }
        }
    }
}

@Composable
fun ConnectScreen(app: PulsHealthApp, form: ConnectForm, canClose: Boolean) {
    val context = LocalContext.current
    if (canClose) BackHandler(onBack = form::close)

    Screen(stringResource(R.string.connect_title), onBack = form::close.takeIf { canClose }) {
        FilledTonalButton(
            onClick = {
                val clip = context.getSystemService(ClipboardManager::class.java).primaryClip
                form.fill(clip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.coerceToText(context)?.toString().orEmpty())
            },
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
            { form.connect(app) },
            Modifier.fillMaxWidth().heightIn(min = 52.dp),
            enabled = !form.connecting && form.address.text.isNotBlank() && form.token.text.isNotBlank(),
        ) {
            if (form.connecting) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
            else Text(stringResource(R.string.connect_button))
        }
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

private fun message(failure: PairingCode.Failure): Int = when (failure) {
    PairingCode.Failure.NOT_A_PAIRING_CODE -> R.string.connect_nothing
    PairingCode.Failure.INCOMPLETE -> R.string.connect_incomplete
    PairingCode.Failure.BAD_ADDRESS -> R.string.connect_bad_address
    PairingCode.Failure.BAD_USER -> R.string.connect_bad_user
    PairingCode.Failure.ONE_TIME_LINK -> R.string.connect_once
    PairingCode.Failure.SETUP_LINK -> R.string.connect_setup
}

private fun message(reason: ServerAddress.Reason): Int = when (reason) {
    ServerAddress.Reason.NOT_ENCRYPTED -> R.string.connect_not_encrypted
    ServerAddress.Reason.HAS_PASSWORD -> R.string.connect_has_password
    else -> R.string.connect_bad_address
}

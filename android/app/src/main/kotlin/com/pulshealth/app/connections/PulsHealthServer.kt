package com.pulshealth.app.connections

import android.content.ActivityNotFoundException
import android.content.Context
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.browser.auth.AuthTabIntent
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.MainButton
import com.pulshealth.app.ui.Screen
import java.net.URI

/**
 * The PulsHealth server, for people without one of their own. The app knows only
 * its website. Where data goes, and the token for it, come back from there as an
 * ordinary pairing code once the person has signed in.
 */
object PulsHealthServer {
    private const val DOMAIN = "pulshealth.com"
    private const val SITE = "https://app.$DOMAIN"
    const val CONNECT = "$SITE/connect/android"
    const val SIGN_UP = "$SITE/signup"
    const val ACCOUNT = "$SITE/account"
    const val DELETE_ACCOUNT = "$SITE/account#delete-account"

    /** The page is a browser, and any site it reached could have sent a code for a server of its own. */
    fun runs(url: String): Boolean {
        val host = URI(url).host?.lowercase() ?: return false
        return host == DOMAIN || host.endsWith(".$DOMAIN")
    }
}

/** Opens a page of the website over the app. False when the phone has no browser. */
fun Context.openPage(url: String): Boolean = try {
    CustomTabsIntent.Builder().build().launchUrl(this, url.toUri())
    true
} catch (_: ActivityNotFoundException) {
    false
}

/** Signing in, and then the one step left. Nothing is sent before Connect. */
@Composable
fun PulsHealthServerScreen(
    app: PulsHealthApp,
    form: ConnectForm,
    onBack: () -> Unit,
    onOther: () -> Unit,
    onConnected: (Long) -> Unit,
) {
    val context = LocalContext.current
    var full by rememberSaveable { mutableStateOf(false) }
    // The browser hands the code to this app alone, where it can. An older one
    // opens it as a link, which MainActivity reads.
    val browser = rememberLauncherForActivityResult(AuthTabIntent.AuthenticateUserResultContract()) { result ->
        val link = result.resultUri
        if (result.resultCode == AuthTabIntent.RESULT_OK && link != null && form.open(app, link.toString()) == YOUR_SERVER) onOther()
    }
    val leave = { form.forgetSignIn(); onBack() }
    BackHandler(onBack = leave)
    Screen(stringResource(R.string.pulshealth_server), leave) {
        if (form.signedIn) {
            Group {
                Item(stringResource(R.string.pulshealth_signed_in), value = form.host)
                Line()
                FirstTypes()
            }
            form.error?.let { Text(stringResource(it), color = MaterialTheme.colorScheme.error) }
            ConnectButton(app, form, onConnected)
        } else {
            MainButton(stringResource(R.string.pulshealth_sign_in), {
                form.startSignIn()
                try {
                    AuthTabIntent.Builder().build().launch(browser, PulsHealthServer.CONNECT.toUri(), "puls")
                } catch (_: ActivityNotFoundException) {
                    form.noBrowser()
                }
            })
            FilledTonalButton({ full = true }, Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
                Text(stringResource(R.string.pulshealth_create))
            }
            form.error?.let { Text(stringResource(it), color = MaterialTheme.colorScheme.error) }
        }
    }
    if (full) {
        AlertDialog(
            onDismissRequest = { full = false },
            title = { Text(stringResource(R.string.pulshealth_full)) },
            text = { Text(stringResource(R.string.pulshealth_full_text)) },
            confirmButton = {
                TextButton({ full = false; if (!context.openPage(PulsHealthServer.SIGN_UP)) form.noBrowser() }) {
                    Text(stringResource(R.string.pulshealth_create))
                }
            },
            dismissButton = { TextButton({ full = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

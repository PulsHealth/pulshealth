package com.pulshealth.app.settings

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import com.pulshealth.app.BuildConfig
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.Tab
import com.pulshealth.app.connections.PulsHealthServer
import com.pulshealth.app.connections.YOUR_SERVER
import com.pulshealth.app.connections.openPage
import com.pulshealth.app.open
import com.pulshealth.app.requests.ask
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.Screen
import kotlinx.coroutines.launch

const val PRO = "settings/pro"
const val PRIVACY = "settings/privacy"
private const val ASK = "settings/ask"

/** The pages of the Settings tab. Every route starts with `settings/`. */
fun NavGraphBuilder.settings(app: PulsHealthApp, nav: NavHostController) {
    composable(Tab.SETTINGS.home) {
        val context = LocalContext.current
        Screen(stringResource(R.string.tab_settings)) {
            Group { Item(stringResource(R.string.pro), value = freeText(), onClick = { nav.navigate(PRO) }) }
            Group { Item(stringResource(R.string.ask_title), onClick = { nav.navigate(ASK) }) }
            Group(stringResource(R.string.account)) {
                Item(stringResource(R.string.account_manage), onClick = { context.openPage(PulsHealthServer.ACCOUNT) })
                Line()
                Item(stringResource(R.string.account_delete), onClick = { context.openPage(PulsHealthServer.DELETE_ACCOUNT) })
                if (app.account.session != null) {
                    Line()
                    Item(stringResource(R.string.sign_out), onClick = { app.scope.launch { app.account.signOut() } })
                }
            }
            Group {
                Item(stringResource(R.string.privacy), onClick = { nav.navigate(PRIVACY) })
                Line()
                Item(stringResource(R.string.version), value = BuildConfig.VERSION_NAME)
            }
        }
    }
    ask(app, nav, ASK, onServer = {
        nav.open(Tab.CONNECTIONS)
        nav.navigate(YOUR_SERVER)
    })
    composable(PRO) { ProScreen(onBack = nav::popBackStack) }
    composable(PRIVACY) { PrivacyScreen(onBack = nav::popBackStack) }
}

@Composable
private fun PrivacyScreen(onBack: () -> Unit) = Screen(stringResource(R.string.privacy), onBack) {
    for (text in listOf(R.string.privacy_what, R.string.privacy_maps, R.string.privacy_deleted, R.string.privacy_stop)) {
        Text(stringResource(text), style = MaterialTheme.typography.bodyLarge)
    }
}

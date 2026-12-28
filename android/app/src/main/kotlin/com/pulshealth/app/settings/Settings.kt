package com.pulshealth.app.settings

import androidx.annotation.DrawableRes
import androidx.annotation.StringRes
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import com.pulshealth.app.BuildConfig
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.Tab
import com.pulshealth.app.connections.HistoryScreen
import com.pulshealth.app.connections.PulsHealthServer
import com.pulshealth.app.connections.YOUR_SERVER
import com.pulshealth.app.connections.openPage
import com.pulshealth.app.open
import com.pulshealth.app.requests.ask
import com.pulshealth.app.reminders.RemindersScreen
import com.pulshealth.app.types.TypeIcon
import com.pulshealth.app.ui.Group
import com.pulshealth.app.ui.Item
import com.pulshealth.app.ui.Line
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.SyncReason
import kotlinx.coroutines.launch

const val PRO = "settings/pro"
const val PRIVACY = "settings/privacy"
private const val ASK = "settings/ask"
private const val PROFILE = "settings/profile"
private const val HISTORY = "settings/connection-history"
private const val REMINDERS = "settings/reminders"

private const val HELP = "https://pulshealth.com/docs/"
private const val REPOSITORY = "https://github.com/PulsHealth/pulshealth"
private const val REPORT = "$REPOSITORY/issues/new/choose"

/** The pages of the Settings tab. Every route starts with `settings/`. */
fun NavGraphBuilder.settings(app: PulsHealthApp, nav: NavHostController, onIntroduction: () -> Unit) {
    composable(Tab.SETTINGS.home) { 
        val signOut = { app.scope.launch { app.signOut() }; Unit }
        SettingsScreen(nav::navigate, onIntroduction, signOut.takeIf { app.account.session != null })
    }
    ask(app, nav, ASK, onServer = {
        nav.open(Tab.CONNECTIONS)
        nav.navigate(YOUR_SERVER)
    })
    composable(PRO) { ProScreen(onBack = nav::popBackStack) }
    composable(PROFILE) {
        val state by app.sync.state.collectAsState()
        if (state.loaded) {
            ProfileScreen(state.profile, state.servers.map { it.server }, onBack = nav::popBackStack) { profile, servers ->
                app.scope.launch {
                    app.sync.save(profile, servers)
                    for (server in servers) app.sync.sync(SyncReason.MANUAL, only = server)
                }
                nav.popBackStack()
            }
        }
    }
    composable(HISTORY) {
        val state by app.sync.state.collectAsState()
        HistoryScreen(state.copies, onBack = nav::popBackStack) { app.scope.launch { app.sync.forget(it) } }
    }
    composable(REMINDERS) { RemindersScreen(app.reminders, onBack = nav::popBackStack) }
    composable(PRIVACY) { PrivacyScreen(onBack = nav::popBackStack) }
}

/** The iPhone's order and colours. */
@Composable
internal fun SettingsScreen(onOpen: (String) -> Unit, onIntroduction: () -> Unit, onSignOut: (() -> Unit)? = null) {
    val context = LocalContext.current
    Screen(stringResource(R.string.tab_settings)) {
        Group { Row(R.string.pro, R.drawable.ic_auto_awesome, BLUE, value = freeText()) { onOpen(PRO) } }
        Group {
            Row(R.string.ask_title, R.drawable.ic_person_add, GREEN) { onOpen(ASK) }
            Line()
            Row(R.string.profile, R.drawable.ic_person, BLUE) { onOpen(PROFILE) }
            Line()
            Row(R.string.connection_history, R.drawable.ic_history, PURPLE) { onOpen(HISTORY) }
            Line()
            Row(R.string.reminders, R.drawable.ic_notifications, RED) { onOpen(REMINDERS) }
        }
        Group(stringResource(R.string.account)) {
            Item(stringResource(R.string.account_manage), onClick = { context.openPage(PulsHealthServer.ACCOUNT) })
            Line()
            Item(stringResource(R.string.account_delete), onClick = { context.openPage(PulsHealthServer.DELETE_ACCOUNT) })
            if (onSignOut != null) {
                Line()
                Item(stringResource(R.string.sign_out), onClick = onSignOut)
            }
        }
        Group {
            Row(R.string.help, R.drawable.ic_help, BLUE, isWebPage = true) { context.openPage(HELP) }
            Line()
            Row(R.string.report_problem, R.drawable.ic_bug_report, RED, isWebPage = true) { context.openPage(REPORT) }
            Line()
            Row(R.string.show_introduction, R.drawable.ic_waving_hand, TEAL, onClick = onIntroduction)
        }
        Group {
            Row(R.string.privacy, R.drawable.ic_lock, GREEN) { onOpen(PRIVACY) }
            Line()
            Row(R.string.source_code, R.drawable.ic_code, INDIGO, isWebPage = true) { context.openPage(REPOSITORY) }
            Line()
            Item(stringResource(R.string.version), value = BuildConfig.VERSION_NAME)
        }
    }
}

private val BLUE = Color(0xFF0092FF)
private val PURPLE = Color(0xFFAF52DE)
private val RED = Color(0xFFFF453A)
private val TEAL = Color(0xFF30B0C7)
private val GREEN = Color(0xFF34C759)
private val INDIGO = Color(0xFF5E5CE6)

@Composable
private fun Row(
    @StringRes title: Int,
    @DrawableRes icon: Int,
    color: Color,
    value: String? = null,
    isWebPage: Boolean = false,
    onClick: () -> Unit,
) = Item(
    stringResource(title), value = value, onClick = onClick, leading = { TypeIcon(icon, color) },
    arrow = if (isWebPage) R.drawable.ic_arrow_outward else R.drawable.ic_chevron,
)

@Composable
private fun PrivacyScreen(onBack: () -> Unit) = Screen(stringResource(R.string.privacy), onBack) {
    for (text in listOf(R.string.privacy_what, R.string.privacy_maps, R.string.privacy_deleted, R.string.privacy_stop)) {
        Text(stringResource(text), style = MaterialTheme.typography.bodyLarge)
    }
}

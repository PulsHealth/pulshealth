package com.pulshealth.app

import androidx.annotation.DrawableRes
import androidx.annotation.StringRes
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.navigation.NavDestination.Companion.hierarchy
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.NavHostController
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navigation
import com.pulshealth.app.connections.ConnectForm
import com.pulshealth.app.connections.FILE_REQUEST
import com.pulshealth.app.connections.REQUEST
import com.pulshealth.app.requests.COLLECT
import com.pulshealth.app.requests.JOIN
import com.pulshealth.app.connections.connections
import com.pulshealth.app.explore.explore
import com.pulshealth.app.export.export
import com.pulshealth.app.settings.settings

/**
 * The four tabs. Each is a graph named after [route], begins at `route/home`, and
 * has its pages in a package of its own.
 */
enum class Tab(val route: String, @StringRes val label: Int, @DrawableRes val icon: Int) {
    EXPLORE("explore", R.string.tab_explore, R.drawable.ic_explore),
    EXPORT("export", R.string.tab_export, R.drawable.ic_export),
    CONNECTIONS("connections", R.string.tab_connections, R.drawable.ic_connections),
    SETTINGS("settings", R.string.tab_settings, R.drawable.ic_settings),
    ;

    val home get() = "$route/home"
}

/** To another tab, where the person left it. */
fun NavHostController.open(tab: Tab) = navigate(tab.route) {
    popUpTo(graph.findStartDestination().id) { saveState = true }
    launchSingleTop = true
    restoreState = true
}

/** [page] is where a link or Android itself wants to go. */
@Composable
fun App(app: PulsHealthApp, form: ConnectForm, page: String?, onPageOpened: () -> Unit, onIntroduction: () -> Unit) {
    val nav = rememberNavController()
    val current by nav.currentBackStackEntryAsState()
    Scaffold(
        contentWindowInsets = WindowInsets(0.dp),
        bottomBar = {
            NavigationBar {
                for (tab in Tab.entries) {
                    val selected = current?.destination?.hierarchy?.any { it.route == tab.route } == true
                    NavigationBarItem(
                        selected = selected,
                        onClick = {
                            // Again on the same tab: back to its first page. A link's
                            // request stays until it is answered or closed.
                            if (!selected) nav.open(tab)
                            else if (current?.destination?.route !in setOf(REQUEST, FILE_REQUEST, JOIN, COLLECT)) nav.popBackStack(tab.home, inclusive = false)
                        },
                        icon = { Icon(painterResource(tab.icon), null) },
                        label = { Text(stringResource(tab.label)) },
                    )
                }
            }
        },
    ) { insets ->
        NavHost(nav, Tab.EXPLORE.route, Modifier.padding(insets).consumeWindowInsets(insets)) {
            navigation(Tab.EXPLORE.home, Tab.EXPLORE.route) { explore(app, nav) }
            navigation(Tab.EXPORT.home, Tab.EXPORT.route) { export(app, nav) }
            navigation(Tab.CONNECTIONS.home, Tab.CONNECTIONS.route) { connections(app, nav, form) }
            navigation(Tab.SETTINGS.home, Tab.SETTINGS.route) { settings(app, nav, onIntroduction) }
        }
    }
    LaunchedEffect(page) {
        if (page == null) return@LaunchedEffect
        nav.open(Tab.entries.first { page.startsWith("${it.route}/") })
        if (page.endsWith("/home")) nav.popBackStack(page, inclusive = false) else nav.navigate(page) { launchSingleTop = true }
        onPageOpened()
    }
}

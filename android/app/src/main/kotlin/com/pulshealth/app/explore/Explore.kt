package com.pulshealth.app.explore

import androidx.activity.ComponentActivity
import androidx.activity.compose.LocalActivity
import androidx.compose.runtime.Composable
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.Tab
import com.pulshealth.app.export.AddToExport
import com.pulshealth.app.open
import com.pulshealth.sync.HealthConnectReader

/** The pages of the Explore tab. Every route starts with `explore/`. */
fun NavGraphBuilder.explore(app: PulsHealthApp, nav: NavHostController) {
    composable(Tab.EXPLORE.home) {
        ExplorePage(exploreModel(app), onOpen = { nav.navigate(TYPE + it.id) { launchSingleTop = true } })
    }
    composable("$TYPE{id}") { entry ->
        val type = exploreTypes.find { it.id == entry.arguments?.getString("id") } ?: return@composable
        TypePage(
            exploreModel(app), type, onBack = nav::popBackStack,
            actions = { AddToExport(app.export.draft, type.record, { app.export.change { it } }) { nav.open(Tab.EXPORT) } },
        )
    }
}

private const val TYPE = "explore/type/"

/** One for the whole tab, so that a page knows what the list has read. */
@Composable
private fun exploreModel(app: PulsHealthApp): ExploreModel =
    viewModel(LocalActivity.current as ComponentActivity) { ExploreModel(HealthConnectReader(app)) }

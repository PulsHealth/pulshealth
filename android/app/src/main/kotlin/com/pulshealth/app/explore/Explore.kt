package com.pulshealth.app.explore

import androidx.compose.ui.res.stringResource
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.Tab
import com.pulshealth.app.ui.Screen

/** The pages of the Explore tab. Every route starts with `explore/`. */
@Suppress("UNUSED_PARAMETER") // both are for the pages to come
fun NavGraphBuilder.explore(app: PulsHealthApp, nav: NavHostController) {
    composable(Tab.EXPLORE.home) {
        Screen(stringResource(R.string.tab_explore)) {}
    }
}

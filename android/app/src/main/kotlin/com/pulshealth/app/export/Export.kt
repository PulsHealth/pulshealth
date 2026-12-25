package com.pulshealth.app.export

import androidx.compose.ui.res.stringResource
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.composable
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.Tab
import com.pulshealth.app.ui.Screen

/** The pages of the Export tab. Every route starts with `export/`. */
@Suppress("UNUSED_PARAMETER") // both are for the pages to come
fun NavGraphBuilder.export(app: PulsHealthApp, nav: NavHostController) {
    composable(Tab.EXPORT.home) {
        Screen(stringResource(R.string.tab_export)) {}
    }
}

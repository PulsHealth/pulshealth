package com.pulshealth.app

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.IconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.LargeTopAppBar
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

/** What opens over the first screen. */
enum class Page { PRO, PRIVACY }

@Composable
fun App(
    app: PulsHealthApp,
    form: ConnectForm,
    page: Page?,
    onPage: (Page?) -> Unit,
) {
    val state by app.sync.state.collectAsState()
    when {
        page != null -> {
            BackHandler { onPage(null) }
            when (page) {
                Page.PRO -> ProScreen(onBack = { onPage(null) })
                Page.PRIVACY -> PrivacyScreen(onBack = { onPage(null) })
            }
        }
        !state.loaded -> Unit
        state.server == null || form.isOpen -> ConnectScreen(app, form, canClose = state.server != null)
        else -> HomeScreen(app, state, onPage)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Screen(
    title: String,
    onBack: (() -> Unit)? = null,
    actions: @Composable () -> Unit = {},
    content: @Composable ColumnScope.() -> Unit,
) {
    val scroll = TopAppBarDefaults.exitUntilCollapsedScrollBehavior()
    Scaffold(
        modifier = Modifier.nestedScroll(scroll.nestedScrollConnection),
        topBar = {
            LargeTopAppBar(
                title = { Text(title) },
                navigationIcon = {
                    if (onBack != null) {
                        IconButton(onBack) { Icon(painterResource(R.drawable.ic_back), stringResource(R.string.back)) }
                    }
                },
                actions = { actions() },
                scrollBehavior = scroll,
            )
        },
    ) { insets ->
        Column(
            Modifier.padding(insets).imePadding().verticalScroll(rememberScrollState())
                .padding(PaddingValues(16.dp, 8.dp, 16.dp, 32.dp)),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            content = content,
        )
    }
}

@Composable
fun Group(title: String? = null, content: @Composable ColumnScope.() -> Unit) {
    if (title != null) {
        Text(
            title,
            Modifier.padding(start = 4.dp, top = 12.dp).semantics { heading() },
            style = MaterialTheme.typography.titleMedium,
        )
    }
    Card(
        Modifier.fillMaxWidth(),
        colors = CardDefaults.cardColors(MaterialTheme.colorScheme.surfaceContainer),
        content = content,
    )
}

@Composable
private fun PrivacyScreen(onBack: () -> Unit) = Screen(stringResource(R.string.privacy), onBack) {
    for (text in listOf(R.string.privacy_what, R.string.privacy_maps, R.string.privacy_deleted, R.string.privacy_stop)) {
        Text(stringResource(text), style = MaterialTheme.typography.bodyLarge)
    }
}

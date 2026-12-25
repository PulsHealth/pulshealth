package com.pulshealth.app

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.pulshealth.core.SyncReason
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val app get() = application as PulsHealthApp

    private val form by viewModels<ConnectForm>()
    private var page by mutableStateOf<Page?>(null)
    private var openedAt = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        window.isNavigationBarContrastEnforced = false
        if (savedInstanceState == null) read(intent)
        else page = savedInstanceState.getString(PAGE)?.let(Page::valueOf)
        setContent {
            PulsTheme {
                App(app, form, page, onPage = { page = it })
            }
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putString(PAGE, page?.name)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        read(intent)
    }

    private fun read(intent: Intent) {
        // A pairing link only fills in the form.
        if (intent.action == Intent.ACTION_VIEW) intent.dataString?.let(form::open)
        page = if (intent.action == Intent.ACTION_VIEW_PERMISSION_USAGE) Page.PRIVACY else null
    }

    override fun onStart() {
        super.onStart()
        app.scope.launch {
            app.sync.refresh()
            val state = app.sync.state.value
            // Android's own screens also come back through here.
            val now = System.currentTimeMillis()
            if (state.access.types.isNotEmpty() && now - openedAt > 60_000) {
                openedAt = now
                app.sync.sync(SyncReason.FOREGROUND)
            }
        }
    }

    private companion object {
        const val PAGE = "page"
    }
}

package com.pulshealth.app

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.pulshealth.core.SyncReason
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val app get() = application as PulsHealthApp

    /** A pairing link that was tapped. It only fills in the form. */
    private var link by mutableStateOf<String?>(null)
    private var showsPrivacy by mutableStateOf(false)
    private var openedAt = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        window.isNavigationBarContrastEnforced = false
        if (savedInstanceState == null) read(intent)
        setContent {
            PulsTheme {
                App(app, link, onLinkRead = { link = null }, showsPrivacy, onPrivacy = { showsPrivacy = it })
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        read(intent)
    }

    private fun read(intent: Intent) {
        if (intent.action == Intent.ACTION_VIEW) link = intent.dataString
        showsPrivacy = intent.action == Intent.ACTION_VIEW_PERMISSION_USAGE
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
}

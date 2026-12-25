package com.pulshealth.app

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import com.pulshealth.app.connections.ConnectForm
import com.pulshealth.app.connections.SHARE
import com.pulshealth.app.connections.YOUR_SERVER
import com.pulshealth.app.connections.serverPage
import com.pulshealth.app.introduction.Introduction
import com.pulshealth.app.reminders.ReminderQuestion
import com.pulshealth.app.reminders.Reminders
import com.pulshealth.app.settings.PRIVACY
import com.pulshealth.app.ui.PulsTheme
import com.pulshealth.core.FileRequest
import com.pulshealth.core.SignIn
import com.pulshealth.core.SyncReason
import com.pulshealth.core.member.InvitationLink
import com.pulshealth.core.sharing.SharedLink
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val app get() = application as PulsHealthApp

    private val form by viewModels<ConnectForm>()

    /** Where the intent that opened the app wants to go. */
    private var page by mutableStateOf<String?>(null)
    /** The introduction. Whoever comes in by a link has something else to do. */
    private var seen by mutableStateOf(true)
    private var openedAt = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        seen = app.introduction.value
        window.isNavigationBarContrastEnforced = false
        if (savedInstanceState == null) read(intent)
        setContent {
            PulsTheme {
                var again by rememberSaveable { mutableStateOf(false) }
                if (!seen || again) {
                    Introduction(onDone = { seen(); again = false }, onClose = if (seen) ({ again = false }) else null)
                } else {
                    App(app, form, page, onPageOpened = { page = null }, onIntroduction = { again = true })
                    ReminderQuestion(app.reminders)
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        read(intent)
    }

    private fun read(intent: Intent) {
        when (intent.action) {
            // Shows what the link asks for, and does nothing else.
            Intent.ACTION_VIEW -> {
                val link = intent.dataString.orEmpty()
                // From a browser that can't hand it back to the page that asked.
                if (link.startsWith(SignIn.CALLBACK)) {
                    app.mainScope.launch { app.account.finish(link) }
                    return
                }
                if (InvitationLink.isFix(link)) {
                    app.mainScope.launch {
                        app.sync.refresh()
                        page = form.open(app, link)
                    }
                    return seen()
                }
                val isRequest = FileRequest.isOne(link) || InvitationLink.isOne(link) || SharedLink.isOne(link)
                // A page that shows what is wrong with it.
                page = form.open(app, link) ?: if (isRequest) SHARE else YOUR_SERVER
            }
            Intent.ACTION_VIEW_PERMISSION_USAGE -> page = PRIVACY
            Reminders.OPEN -> page = intent.getLongExtra(Reminders.SERVER, 0).takeIf { it > 0 }?.let(::serverPage) ?: Tab.CONNECTIONS.home
            else -> return
        }
        seen()
    }

    private fun seen() {
        seen = true
        app.introduction.value = true
    }

    override fun onStart() {
        super.onStart()
        app.scope.launch {
            app.sync.refresh()
            val state = app.sync.state.value
            // Before the sync, which would take back what brought the person here.
            app.reminders.opened(state.servers)
            // Android's own screens also come back through here.
            val now = System.currentTimeMillis()
            if (state.access.types.isNotEmpty() && now - openedAt > 60_000) {
                openedAt = now
                app.sync.sync(SyncReason.FOREGROUND)
            }
        }
    }
}

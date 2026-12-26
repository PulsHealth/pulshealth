package com.pulshealth.app

import android.app.Application
import com.pulshealth.app.export.ExportModel
import com.pulshealth.app.introduction.IntroductionSeen
import com.pulshealth.app.reminders.Reminders
import com.pulshealth.app.requests.Ask
import com.pulshealth.app.requests.SignedIn
import com.pulshealth.sync.Exporter
import com.pulshealth.sync.OnScreen
import com.pulshealth.sync.SessionStore
import com.pulshealth.sync.SyncController
import com.pulshealth.sync.SyncHost
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob

class PulsHealthApp : Application(), SyncHost {
    private val clientVersion = "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})"

    /** A sync goes on when the screen turns or closes. */
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    /** The same for work that changes what a page shows. */
    val mainScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    override val sync by lazy {
        SyncController(this, clientVersion, onScreen, account.server, onSettled = { reminders.update(it) })
    }

    /** Before any page, so that it knows of the first one. */
    private val onScreen = OnScreen(this)

    val introduction by lazy { IntroductionSeen(this) }
    val reminders by lazy { Reminders(this) { onScreen.isInFront } }

    /** Goes on while the person looks at another tab. */
    val exporter by lazy { Exporter(this, onScreen, clientVersion) }
    val export by lazy { ExportModel(this, exporter) }

    /** Asking someone for data, from Settings or Connections. What is chosen stays until there is a link. */
    val ask by lazy { Ask(this) }
    val account by lazy { SignedIn(SessionStore(this)) }

    /** What this phone shares for the account waits until it is back. */
    suspend fun signOut() {
        sync.sharings.signOut()
        account.signOut()
    }

    override fun onCreate() {
        super.onCreate()
        Exporter.deleteOldFiles(this)
    }
}

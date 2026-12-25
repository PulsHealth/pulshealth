package com.pulshealth.app

import android.app.Application
import com.pulshealth.app.export.ExportModel
import com.pulshealth.app.introduction.IntroductionSeen
import com.pulshealth.app.reminders.Reminders
import com.pulshealth.sync.Exporter
import com.pulshealth.sync.OnScreen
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
        SyncController(this, clientVersion, onScreen, onSettled = { reminders.update(it) })
    }

    /** Before any page, so that it knows of the first one. */
    private val onScreen = OnScreen(this)

    val introduction by lazy { IntroductionSeen(this) }
    val reminders by lazy { Reminders(this) { onScreen.isInFront } }

    /** Goes on while the person looks at another tab. */
    val exporter by lazy { Exporter(this, onScreen, clientVersion) }
    val export by lazy { ExportModel(this, exporter) }

    override fun onCreate() {
        super.onCreate()
        Exporter.deleteOldFiles(this)
    }
}

package com.pulshealth.app

import android.app.Application
import com.pulshealth.sync.SyncController
import com.pulshealth.sync.SyncHost
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob

class PulsHealthApp : Application(), SyncHost {
    /** A sync goes on when the screen turns or closes. */
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    override val sync by lazy {
        SyncController(this, "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
    }
}

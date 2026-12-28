package com.pulshealth.sync

import android.app.Activity
import android.app.Application
import android.os.Bundle
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first

/**
 * Whether the app is in front of the person. Android answers an app that is
 * not, and may not read in the background, with nothing instead of an error.
 */
class OnScreen(app: Application) : Application.ActivityLifecycleCallbacks {
    private val inFront = MutableStateFlow(false)
    val isInFront get() = inFront.value
    private val departures = AtomicInteger()

    init {
        app.registerActivityLifecycleCallbacks(this)
    }

    /**
     * What [read] gave while the app was in front from its beginning to its
     * end; it is repeated until that is so. [onAway] hears of each wait.
     */
    suspend fun <T> whole(onAway: () -> Unit = {}, read: suspend () -> T): T {
        while (true) {
            if (!inFront.value) {
                onAway()
                inFront.first { it }
            }
            val before = departures.get()
            val answer = runCatching { read() }
            if (departures.get() == before) return answer.getOrThrow()
        }
    }

    override fun onActivityResumed(activity: Activity) {
        inFront.value = true
    }

    override fun onActivityPaused(activity: Activity) {
        departures.incrementAndGet()
        inFront.value = false
    }

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = Unit
    override fun onActivityStarted(activity: Activity) = Unit
    override fun onActivityStopped(activity: Activity) = Unit
    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit
    override fun onActivityDestroyed(activity: Activity) = Unit
}

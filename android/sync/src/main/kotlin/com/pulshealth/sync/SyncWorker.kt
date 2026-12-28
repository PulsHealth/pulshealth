package com.pulshealth.sync

import android.content.Context
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequest
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.pulshealth.core.SyncReason
import java.util.concurrent.TimeUnit

/**
 * Looks for new records about every hour. Health Connect cannot wake an app, so
 * this is as soon as data can leave a phone nobody touches; Android makes it
 * rarer, down to once a day, for an app that is not opened for a week.
 */
class SyncWorker(context: Context, parameters: WorkerParameters) : CoroutineWorker(context, parameters) {
    override suspend fun doWork(): Result {
        val finished = (applicationContext as SyncHost).sync.sync(SyncReason.PERIODIC)
        return if (finished || runAttemptCount >= 2) Result.success() else Result.retry()
    }

    companion object {
        private const val NAME = "sync"

        fun schedule(context: Context) {
            val request = PeriodicWorkRequest.Builder(SyncWorker::class.java, 1, TimeUnit.HOURS)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                // Applying a server also syncs at once, from the screen.
                .setInitialDelay(1, TimeUnit.HOURS)
                .build()
            WorkManager.getInstance(context)
                .enqueueUniquePeriodicWork(NAME, ExistingPeriodicWorkPolicy.KEEP, request)
        }

        fun cancel(context: Context) {
            WorkManager.getInstance(context).cancelUniqueWork(NAME)
        }
    }
}

package com.pulshealth.app.reminders

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.text.format.DateUtils
import androidx.core.content.edit
import androidx.work.CoroutineWorker
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequest
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import com.pulshealth.app.MainActivity
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.connections.PulsHealthServer
import com.pulshealth.app.connections.title
import com.pulshealth.core.ReminderPlan
import com.pulshealth.core.ReminderSettings
import com.pulshealth.core.ReminderSource
import com.pulshealth.core.SyncReason
import com.pulshealth.sync.ServerState
import com.pulshealth.sync.SyncProblem
import java.time.ZoneId
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/**
 * Tells the person when a server has had no data for a while. Nothing comes from
 * the internet: every sync that works moves the date, so a reminder is seen only
 * when none has worked for that long.
 */
class Reminders(private val context: Context, private val isInFront: () -> Boolean) {
    /** What is asked once, over whichever page is open. */
    enum class Question {
        /** Android shows no notification before the person has allowed them. */
        ALLOW,

        /** After a reminder brought the person back. */
        SOONER,
    }

    private val saved = context.getSharedPreferences("reminders", Context.MODE_PRIVATE)
    private val notifications = context.getSystemService(NotificationManager::class.java)
    private val turn = Mutex()
    private var servers = emptyList<ServerState>()

    private val mutableSettings = MutableStateFlow(
        ReminderSettings(
            saved.getBoolean("on", true), saved.getInt("days", ReminderSettings().days), saved.getBoolean("weekly", false),
        ),
    )
    val settings: StateFlow<ReminderSettings> = mutableSettings.asStateFlow()

    private val mutableQuestion = MutableStateFlow<Question?>(null)
    val question: StateFlow<Question?> = mutableQuestion.asStateFlow()

    val isAllowed: Boolean
        get() = context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED &&
            notifications.areNotificationsEnabled() &&
            notifications.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE

    suspend fun change(new: ReminderSettings) {
        mutableSettings.value = new
        saved.edit {
            putBoolean("on", new.isOn)
            putInt("days", new.days)
            putBoolean("weekly", new.weekly)
            // A date that a new choice puts into the past was never promised.
            putLong(CHECKED, System.currentTimeMillis())
        }
        update(servers)
    }

    /** After every sync and every change of a server. */
    suspend fun update(servers: List<ServerState>, now: Long = System.currentTimeMillis()) = turn.withLock {
        this.servers = servers
        val zone = ZoneId.systemDefault()
        val settings = settings.value
        val sources = servers.mapNotNull(::source)
        val due = ReminderPlan.due(sources, settings, saved.getLong(CHECKED, now), now, zone)
        saved.edit { putLong(CHECKED, now) }
        when {
            !ReminderPlan.isOverdue(sources, settings, now, zone) -> notifications.cancel(NOTIFICATION)
            // Someone who has the app open is catching up already.
            due.isNotEmpty() && isAllowed && !isInFront() -> {
                show(due)
                saved.edit { putBoolean(SHOWN, true) }
            }
        }
        schedule(ReminderPlan.next(sources, settings, now, zone), now)
    }

    private fun source(state: ServerState): ReminderSource? {
        if (state.server.paused) return null
        val last = state.runs.firstOrNull()
        // While the PulsHealth server is away for everyone, nobody can fix that.
        val excused = last?.time?.takeIf {
            PulsHealthServer.runs(state.server.url) && last.problem in setOf(SyncProblem.UNREACHABLE.name, SyncProblem.BUSY.name)
        }
        return ReminderSource.of(
            state.server.id, state.server.title,
            state.types.values.map { ReminderSource.Type(it.syncedAt, it.problem != null && it.problem !in PASSING) },
            excused,
        )
    }

    private fun show(due: List<ReminderSource>) {
        notifications.createNotificationChannel(
            NotificationChannel(CHANNEL, context.getString(R.string.reminders), NotificationManager.IMPORTANCE_DEFAULT),
        )
        val one = due.singleOrNull()
        val day = one?.let { DateUtils.formatDateTime(context, it.since, DateUtils.FORMAT_SHOW_DATE or DateUtils.FORMAT_NO_YEAR) }
        val (title, text) = when {
            one == null -> context.resources.getQuantityString(R.plurals.reminder_many, due.size, due.size) to context.getString(R.string.reminder_many_text)
            one.refused -> context.getString(R.string.reminder_refused, one.name) to context.getString(R.string.reminder_refused_text, day)
            else -> context.getString(R.string.reminder_quiet, one.name) to context.getString(R.string.reminder_quiet_text, day)
        }
        val open = PendingIntent.getActivity(
            context, 0,
            Intent(context, MainActivity::class.java).setAction(OPEN).putExtra(SERVER, one?.id ?: 0),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        notifications.notify(
            NOTIFICATION,
            Notification.Builder(context, CHANNEL).setSmallIcon(R.drawable.ic_vital_signs)
                .setColor(context.getColor(R.color.brand))
                .setContentTitle(title).setContentText(text).setStyle(Notification.BigTextStyle().bigText(text))
                .setContentIntent(open).setAutoCancel(true).build(),
        )
    }

    private fun schedule(at: Long?, now: Long) {
        val work = WorkManager.getInstance(context)
        val before = saved.getLong(NEXT, 0)
        // One whose time has come may be what is running right now.
        if (before > now && before != at) work.cancelUniqueWork("$WORK-$before")
        saved.edit { putLong(NEXT, at ?: 0) }
        if (at == null) return
        // Survives a restart, unlike an alarm.
        work.enqueueUniqueWork(
            "$WORK-$at", ExistingWorkPolicy.KEEP,
            OneTimeWorkRequest.Builder(ReminderWorker::class.java).setInitialDelay(at - now, TimeUnit.MILLISECONDS).build(),
        )
    }

    // What is asked once

    /** When the person opens the app. */
    fun opened(servers: List<ServerState>) {
        val cameBack = saved.getBoolean(SHOWN, false)
        saved.edit { putBoolean(SHOWN, false) }
        val settings = settings.value
        if (!settings.isOn) return
        when {
            cameBack && isAllowed && !settings.weekly && !saved.getBoolean(ASKED_SOONER, false) -> {
                saved.edit { putBoolean(ASKED_SOONER, true) }
                mutableQuestion.value = Question.SOONER
            }
            !isAllowed && !saved.getBoolean(ASKED_ALLOW, false) && servers.any { !it.server.paused && it.syncedAt != null } -> {
                saved.edit { putBoolean(ASKED_ALLOW, true) }
                mutableQuestion.value = Question.ALLOW
            }
        }
    }

    fun answered() {
        mutableQuestion.value = null
    }

    companion object {
        const val OPEN = "com.pulshealth.app.REMINDER"
        const val SERVER = "server"
        private const val CHANNEL = "reminders"
        private const val NOTIFICATION = 1
        private const val WORK = "reminder"
        private const val NEXT = "next"
        private const val CHECKED = "checked"
        private const val SHOWN = "shown"
        private const val ASKED_ALLOW = "asked-allow"
        private const val ASKED_SOONER = "asked-sooner"

        /** Problems of a moment, which concern every type and not one. */
        private val PASSING = setOf(SyncProblem.UNREACHABLE.name, SyncProblem.BUSY.name, SyncProblem.HEALTH_CONNECT_BUSY.name)
    }
}

/** Runs when a reminder is due. It tries to sync first, which may make the reminder needless. */
class ReminderWorker(context: Context, parameters: WorkerParameters) : CoroutineWorker(context, parameters) {
    override suspend fun doWork(): Result {
        (applicationContext as PulsHealthApp).sync.sync(SyncReason.PERIODIC)
        return Result.success()
    }
}

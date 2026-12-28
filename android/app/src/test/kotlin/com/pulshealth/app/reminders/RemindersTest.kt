package com.pulshealth.app.reminders

import android.Manifest
import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import androidx.work.Configuration
import androidx.work.WorkManager
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.core.RecordType
import com.pulshealth.sync.Server
import com.pulshealth.sync.ServerState
import com.pulshealth.sync.TypeStatus
import java.time.ZoneId
import java.time.ZonedDateTime
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config as RobolectricConfig

@RunWith(RobolectricTestRunner::class)
@RobolectricConfig(sdk = [36])
class RemindersTest {
    private val app = RuntimeEnvironment.getApplication() as PulsHealthApp
    private var inFront = false
    private val reminders = Reminders(app) { inFront }

    @Before fun allow() {
        shadowOf(app).grantPermissions(Manifest.permission.POST_NOTIFICATIONS)
        if (!WorkManager.isInitialized()) WorkManager.initialize(app, Configuration.Builder().build())
    }

    private fun at(day: Int, hour: Int = 9) =
        ZonedDateTime.of(2027, 3, day, hour, 0, 0, 0, ZoneId.systemDefault()).toInstant().toEpochMilli()

    private fun server(syncedAt: Long, id: Long = 1, paused: Boolean = false, url: String = "https://sync.example.com") = ServerState(
        Server(id, url, "user", if (id == 1L) "Home" else "Coach", setOf(RecordType.STEPS), maps = true, from = null, paused),
        emptyMap(), emptyList(), emptyList(), syncing = false, mapOf(RecordType.STEPS to TypeStatus(syncedAt)),
    )

    private fun shown(): String? =
        shadowOf(app.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).allNotifications
            .singleOrNull()?.extras?.getString(Notification.EXTRA_TITLE)

    private fun update(now: Long, vararg servers: ServerState) = runBlocking { reminders.update(servers.toList(), now) }

    @Test fun `comes once, and a sync takes it back`() {
        update(at(1), server(at(1)))
        update(at(8, 9), server(at(1)))
        assertNull(shown())
        update(at(8, 11), server(at(1)))
        assertEquals("Home stopped getting data", shown())
        update(at(8, 12), server(at(8, 12)))
        assertNull(shown())
    }

    @Test fun `one reminder is about all that stopped`() {
        update(at(1), server(at(1)), server(at(2), id = 2))
        update(at(20), server(at(1)), server(at(2), id = 2))
        assertEquals("2 connections stopped getting data", shown())
    }

    @Test fun `says nothing about a paused server, or to someone who has the app open`() {
        update(at(1), server(at(1), paused = true))
        update(at(20), server(at(1), paused = true))
        assertNull(shown())
        inFront = true
        update(at(20), server(at(1)))
        assertNull(shown())
    }

    @Test fun `asks about more only after a reminder, and once`() {
        reminders.opened(listOf(server(at(1))))
        assertNull(reminders.question.value)
        update(at(1), server(at(1)))
        update(at(20), server(at(1)))
        reminders.opened(listOf(server(at(1))))
        assertEquals(Reminders.Question.SOONER, reminders.question.value)
        reminders.answered()
        reminders.opened(listOf(server(at(1))))
        assertNull(reminders.question.value)
    }

    @Test fun `asks to be allowed once something was sent`() {
        shadowOf(app).denyPermissions(Manifest.permission.POST_NOTIFICATIONS)
        reminders.opened(emptyList())
        assertNull(reminders.question.value)
        reminders.opened(listOf(server(at(1))))
        assertEquals(Reminders.Question.ALLOW, reminders.question.value)
    }
}

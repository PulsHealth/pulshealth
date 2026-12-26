package com.pulshealth.app

import android.content.pm.PackageManager
import android.graphics.Bitmap
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onRoot
import com.pulshealth.app.connections.ActivityScreen
import com.pulshealth.app.connections.CameraIsOff
import com.pulshealth.app.connections.ConnectForm
import com.pulshealth.app.connections.ConnectScreen
import com.pulshealth.app.connections.ConnectionsScreen
import com.pulshealth.app.connections.HistoryScreen
import com.pulshealth.app.connections.PULSHEALTH_SERVER
import com.pulshealth.app.connections.PulsHealthServerScreen
import com.pulshealth.app.connections.Review
import com.pulshealth.app.connections.ReviewScreen
import com.pulshealth.app.connections.SamplesScreen
import com.pulshealth.app.connections.ScanPage
import com.pulshealth.app.connections.ServerAggregatesScreen
import com.pulshealth.app.connections.ServerScreen
import com.pulshealth.app.connections.ServerSettingsScreen
import com.pulshealth.app.connections.TypeSyncScreen
import com.pulshealth.app.connections.YOUR_SERVER
import com.pulshealth.app.export.AddToExportQuestion
import com.pulshealth.app.export.Amount
import com.pulshealth.app.export.CustomAmount
import com.pulshealth.app.export.ExportDraft
import com.pulshealth.app.export.series
import com.pulshealth.app.introduction.Introduction
import com.pulshealth.app.reminders.ReminderQuestionText
import com.pulshealth.app.reminders.Reminders
import com.pulshealth.app.reminders.RemindersScreen
import com.pulshealth.app.settings.ProScreen
import com.pulshealth.app.settings.ProfileScreen
import com.pulshealth.app.settings.SettingsScreen
import com.pulshealth.app.types.commonTypes
import com.pulshealth.app.ui.PulsTheme
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.Link
import com.pulshealth.core.Profile
import com.pulshealth.core.RecordType
import com.pulshealth.core.TypeProgress
import com.pulshealth.sync.RunEntry
import com.pulshealth.sync.SentCopy
import com.pulshealth.sync.Server
import com.pulshealth.sync.ServerState
import com.pulshealth.sync.SyncState
import com.pulshealth.sync.TypeStatus
import java.io.File
import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.ParameterizedRobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Opens the connection pages without a phone, and draws them into `app/build/pictures`. */
@RunWith(ParameterizedRobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36])
class ConnectionsPicturesTest(private val look: String) {
    @get:Rule val screen = createComposeRule()

    private val app get() = RuntimeEnvironment.getApplication() as PulsHealthApp

    private fun picture(name: String, page: @Composable () -> Unit) {
        RuntimeEnvironment.setQualifiers("w412dp-h915dp-${if (look == "dark") "night" else "notnight"}-420dpi")
        screen.setContent { PulsTheme { Surface(Modifier.fillMaxSize()) { page() } } }
        screen.waitForIdle()
        val file = File("build/pictures", "$name-$look.png").apply { parentFile!!.mkdirs() }
        file.outputStream().use {
            val dialog = screen.onAllNodes(isDialog()).fetchSemanticsNodes().isNotEmpty()
            (if (dialog) screen.onNode(isDialog()) else screen.onRoot()).captureToImage().asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, it)
        }
    }

    private val now = System.currentTimeMillis()

    private val summed = mapOf(
        RecordType.STEPS to setOf(Amount.DAILY_SUM, Amount.HOURLY_SUM), RecordType.HEART_RATE to setOf(Amount.HOURLY_AVERAGE),
        RecordType.WEIGHT to setOf(Amount.WEEKLY_AVERAGE),
    ).series()

    private fun server(id: Long, host: String, name: String?, types: Set<RecordType>, sent: Long, maps: List<String>) =
        ServerState(
            Server(id, "https://$host", "user", name, types, maps = true, from = null, paused = false, aggregates = summed, features = setOf("records", "recordAggregates", "recordProfile"), getsProfile = id == 1L),
            progress = types.associateWith { progress(it, sent) },
            waitingRoutes = maps,
            runs = listOf(
                run(5, "manual", sent = 12, maps = 1), run(65, "periodic", sent = 184, deleted = 1), run(125, "periodic"),
                run(185, "foreground", problem = "UNREACHABLE"), run(245, "periodic", sent = 210),
            ),
            syncing = false,
            types = types.associateWith {
                if (it == RecordType.OXYGEN_SATURATION) TypeStatus(now - 26 * 60 * 60_000L, "REFUSED", now - 5 * 60_000L, "400 invalid record")
                else TypeStatus(now - 5 * 60_000L)
            },
        )

    /** Uneven, as on a real phone: thousands of heart rates and one weight a day. */
    private fun progress(type: RecordType, sent: Long): TypeProgress {
        val share = when (type) {
            RecordType.HEART_RATE -> 0.61
            RecordType.STEPS -> 0.17
            RecordType.ACTIVE_CALORIES_BURNED -> 0.09
            RecordType.DISTANCE -> 0.08
            RecordType.WORKOUT -> 0.013
            RecordType.WEIGHT -> 0.019
            else -> 0.002
        }
        return TypeProgress(readBackTo = now - 803 * DAY, historyComplete = true, recordsSent = (sent * share).toLong() + type.ordinal, newest = now - 14 * 60_000L)
    }

    private fun run(minutes: Int, reason: String, sent: Int = 0, deleted: Int = 0, maps: Int = 0, problem: String? = null) =
        RunEntry(
            now - minutes * 60_000L, reason, sent, deleted, maps, problem, null, duration = 2_400L + sent * 11,
            types = if (sent == 0) emptyMap() else mapOf("HeartRateRecord" to sent * 2 / 3, "StepsRecord" to sent - sent * 2 / 3),
        )

    private val home = server(1, "sync.example.com", "Home", commonTypes.toSet(), 48_213, listOf("a", "b"))
    private val state = SyncState(
        loaded = true,
        access = HealthAccess(RecordType.entries.mapTo(HashSet()) { it.wire }, background = true, history = true),
        servers = listOf(home, server(2, "coach.example.org", null, setOf(RecordType.WORKOUT), 2_904, emptyList())),
        copies = listOf(
            SentCopy(1, now - 5 * DAY, "https://study.example.net", "user", setOf(RecordType.STEPS), now - 40 * DAY..now - 10 * DAY),
        ),
    )

    private fun review(kind: String): Review {
        val types = listOf("QuantityTypeIdentifierStepCount", "QuantityTypeIdentifierHeartRate", "CategoryTypeIdentifierSleepAnalysis", "WorkoutTypeIdentifier")
        val link = "puls://$kind?url=https%3A%2F%2Ftrainer.example.com&token=t&user=5ea4d000-0000-4000-8000-000000000001" +
            "&types=${types.joinToString(",") { "HK$it" }}&workouts=routes&name=Sam&message=For%20your%20training%20plan" +
            "&from=2026-11-01&to=2026-11-30"
        return Review((Link.parse(link) as Link.Result.Valid).link)
    }

    @Test fun first() = picture("01-first-connection") { ConnectionsScreen(SyncState(loaded = true), {}, {}, {}) }
    @Test fun connections() = picture("02-connections") { ConnectionsScreen(state, {}, {}, {}) }
    @Test fun server() = picture("03-server") { ServerScreen(app, state, home, {}, {}, {}, {}, {}, {}) }
    @Test fun samples() = picture("04-raw-samples") { SamplesScreen(app, home) {} }
    @Test fun activity() = picture("05-activity") { ActivityScreen(home, home.runs) {} }
    @Test fun connect() {
        shadowOf(app.packageManager).setSystemFeature(PackageManager.FEATURE_CAMERA_ANY, true)
        val form = ConnectForm()
        picture("06-your-server") { ConnectScreen(app, form, {}, {}, {}, {}) }
    }
    @Test fun signIn() {
        val form = ConnectForm()
        picture("10-pulshealth-server") { PulsHealthServerScreen(app, form, {}, {}, {}) }
    }
    @Test fun signedIn() {
        val form = ConnectForm()
        form.startSignIn()
        val code = "puls://pair?url=https%3A%2F%2Fsync.pulshealth.com&token=t&user=5ea4d000-0000-4000-8000-000000000001"
        assertEquals(PULSHEALTH_SERVER, form.open(app, code))
        picture("11-signed-in") { PulsHealthServerScreen(app, form, {}, {}, {}) }
        // The same code from anywhere else, and another server's from the same page, show their address.
        form.forgetSignIn()
        assertEquals(YOUR_SERVER, form.open(app, code))
        form.startSignIn()
        assertEquals(YOUR_SERVER, form.open(app, code.replace("pulshealth.com", "pulshealth.com.example.org")))
    }
    @Test fun setupLink() = picture("07-setup-link") { ReviewScreen(app, state, review("pair"), {}, {}) }
    @Test fun oneTimeLink() = picture("08-one-time-link") { ReviewScreen(app, state, review("once"), {}, {}) }
    @Test fun type() = picture("12-type") { TypeSyncScreen(app, state, home, RecordType.HEART_RATE) {} }
    @Test fun typeWithError() = picture("13-type-error") { TypeSyncScreen(app, state, home, RecordType.OXYGEN_SATURATION) {} }
    @Test fun serverSettings() = picture("14-connection-settings") { ServerSettingsScreen(app, home, {}, {}) }
    @Test fun history() = picture("15-history") { HistoryScreen(state.copies, {}, {}) }
    @Test fun settings() = picture("16-settings") { SettingsScreen({}, {}) }
    @Test fun reminders() = picture("17-reminders") { RemindersScreen(app.reminders) {} }
    @Test fun askAllow() = picture("18-ask-allow") { ReminderQuestionText(Reminders.Question.ALLOW, 7) {} }
    @Test fun askSooner() = picture("19-ask-sooner") { ReminderQuestionText(Reminders.Question.SOONER, 7) {} }
    @Test fun introduction() = picture("20-introduction-1") { Introduction({}) }
    @Test fun introductionExport() = picture("20-introduction-2") { Introduction({}, firstPage = 1) }
    @Test fun introductionSync() = picture("20-introduction-3") { Introduction({}, firstPage = 2) }
    @Test fun introductionHealth() = picture("20-introduction-4") { Introduction({}, firstPage = 3) }
    @Test fun aggregates() = picture("24-server-aggregates") { ServerAggregatesScreen(app, SyncState(), home) {} }
    @Test fun custom() = picture("25-custom-aggregate") {
        CustomAmount(RecordType.HEART_RATE, setOf(Amount.DAILY_AVERAGE, Amount.HOURLY_MAX), {}) {}
    }
    @Test fun addToExport() = picture("26-add-to-export") {
        AddToExportQuestion(ExportDraft(), RecordType.HEART_RATE, {}) {}
    }
    @Test fun profile() = picture("27-profile") {
        ProfileScreen(Profile("Alex Moreau", "alex@example.com", LocalDate.of(1990, 5, 17), Profile.Sex.FEMALE), state.servers.map { it.server }, {}) { _, _ -> }
    }
    @Test fun scan() = picture("21-scan") { ScanPage(null, {}) {} }
    @Test fun scanOther() = picture("22-scan-other-code") { ScanPage(R.string.scan_not_ours, {}) {} }
    @Test fun scanOff() = picture("23-scan-camera-off") { CameraIsOff({}, {}) }
    @Test fun pro() = picture("09-pro") { ProScreen {} }

    companion object {
        private const val DAY = 86_400_000L

        @JvmStatic
        @ParameterizedRobolectricTestRunner.Parameters(name = "{0}")
        fun looks() = listOf("dark", "light")
    }
}

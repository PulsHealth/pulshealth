package com.pulshealth.app

import android.graphics.Bitmap
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onRoot
import com.pulshealth.app.connections.ActivityScreen
import com.pulshealth.app.connections.ConnectForm
import com.pulshealth.app.connections.ConnectScreen
import com.pulshealth.app.connections.ConnectionsScreen
import com.pulshealth.app.connections.PULSHEALTH_SERVER
import com.pulshealth.app.connections.PulsHealthServerScreen
import com.pulshealth.app.connections.Review
import com.pulshealth.app.connections.ReviewScreen
import com.pulshealth.app.connections.SamplesScreen
import com.pulshealth.app.connections.ServerScreen
import com.pulshealth.app.connections.YOUR_SERVER
import com.pulshealth.app.settings.ProScreen
import com.pulshealth.app.types.commonTypes
import com.pulshealth.app.ui.PulsTheme
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.Link
import com.pulshealth.core.RecordType
import com.pulshealth.core.TypeProgress
import com.pulshealth.sync.RunEntry
import com.pulshealth.sync.SentCopy
import com.pulshealth.sync.Server
import com.pulshealth.sync.ServerState
import com.pulshealth.sync.SyncState
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.ParameterizedRobolectricTestRunner
import org.robolectric.RuntimeEnvironment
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
            screen.onRoot().captureToImage().asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, it)
        }
    }

    private val now = System.currentTimeMillis()

    private fun server(id: Long, host: String, name: String?, types: Set<RecordType>, sent: Long, maps: List<String>) =
        ServerState(
            Server(id, "https://$host", "user", name, types, maps = true, from = null, paused = false),
            progress = mapOf(RecordType.WEIGHT to TypeProgress(recordsSent = sent)),
            waitingRoutes = maps,
            runs = listOf(
                run(5, "manual", sent = 12, maps = 1), run(65, "periodic", sent = 184, deleted = 1), run(125, "periodic"),
                run(185, "foreground", problem = "UNREACHABLE"), run(245, "periodic", sent = 210),
            ),
            syncing = false,
        )

    private fun run(minutes: Int, reason: String, sent: Int = 0, deleted: Int = 0, maps: Int = 0, problem: String? = null) =
        RunEntry(now - minutes * 60_000L, reason, sent, deleted, maps, problem, null)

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
    @Test fun server() = picture("03-server") { ServerScreen(app, state, home, {}, {}, {}) }
    @Test fun samples() = picture("04-raw-samples") { SamplesScreen(app, home) {} }
    @Test fun activity() = picture("05-activity") { ActivityScreen(home) {} }
    @Test fun connect() {
        val form = ConnectForm()
        picture("06-your-server") { ConnectScreen(app, form, {}, {}, {}) }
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
    @Test fun pro() = picture("09-pro") { ProScreen {} }

    companion object {
        private const val DAY = 86_400_000L

        @JvmStatic
        @ParameterizedRobolectricTestRunner.Parameters(name = "{0}")
        fun looks() = listOf("dark", "light")
    }
}

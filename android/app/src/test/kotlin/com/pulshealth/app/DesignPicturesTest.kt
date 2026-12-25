package com.pulshealth.app

import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.graphics.Bitmap
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.unit.dp
import androidx.navigation.compose.rememberNavController
import com.pulshealth.app.connections.ConnectionsScreen
import com.pulshealth.app.connections.ServerScreen
import com.pulshealth.app.explore.*
import com.pulshealth.app.export.*
import com.pulshealth.app.introduction.Introduction
import com.pulshealth.app.types.commonTypes
import com.pulshealth.app.ui.PulsTheme
import com.pulshealth.core.*
import com.pulshealth.sync.*
import java.io.File
import java.util.TimeZone
import org.junit.*
import org.junit.runner.RunWith
import org.robolectric.ParameterizedRobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Trial designs: PULS_SAMPLE_RECORDS=<file> PULS_PICTURES=<folder> PULS_PAGES=tiles,steps,server ./gradlew :app:testDebugUnitTest --rerun --tests '*DesignPicturesTest*' */
@RunWith(ParameterizedRobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36])
class DesignPicturesTest(private val name: String, private val look: String) {
    @get:Rule val screen = createComposeRule()
    private val app get() = RuntimeEnvironment.getApplication() as PulsHealthApp
    private val now = System.currentTimeMillis()

    private fun server(id: Long, host: String, name: String?, types: Set<RecordType>, sent: Long): ServerState {
        val shares = mapOf(RecordType.HEART_RATE to 0.61, RecordType.STEPS to 0.17, RecordType.ACTIVE_CALORIES_BURNED to 0.09, RecordType.DISTANCE to 0.08, RecordType.WEIGHT to 0.019, RecordType.WORKOUT to 0.013)
        return ServerState(
            Server(id, "https://$host", "user", name, types, maps = true, from = null, paused = false, features = setOf("records", "recordAggregates", "recordProfile")),
            progress = types.associateWith { TypeProgress(readBackTo = now - 803 * 86_400_000L, historyComplete = true, recordsSent = (sent * (shares[it] ?: 0.002)).toLong() + it.ordinal, newest = now - 14 * 60_000L) },
            waitingRoutes = emptyList(),
            runs = listOf(RunEntry(now - 5 * 60_000L, "manual", 12, 0, 1, null, null, duration = 2_500L, types = mapOf("StepsRecord" to 12))),
            syncing = false, types = types.associateWith { TypeStatus(now - 5 * 60_000L) },
        )
    }

    @Composable private fun Page(model: ExploreModel) {
        val home = server(1, "sync.example.com", "Home", commonTypes.toSet(), 48_213)
        val state = SyncState(loaded = true, access = HealthAccess(RecordType.entries.mapTo(HashSet()) { it.wire }, background = true, history = true),
            servers = listOf(home, server(2, "coach.example.org", null, setOf(RecordType.WORKOUT), 2_904)))
        when (name) {
            "list" -> ExplorePage(model) {}
            "tiles" -> tiles(model)
            "connections" -> ConnectionsScreen(state, {}, {}, {})
            "server" -> ServerScreen(app, state, home, {}, {}, {}, {}, {}, {})
            "export" -> ChoosingScreen(ExportModel(app, app.exporter).also { it.change { copy(types = commonTypes.toSet() + RecordType.WORKOUT, routes = true, workoutDetails = true,
                aggregates = mapOf(RecordType.STEPS to setOf(Amount.DAILY_SUM), RecordType.HEART_RATE to setOf(Amount.DAILY_AVERAGE))) } }, rememberNavController())
            "welcome" -> Introduction({})
            "health" -> Introduction({}, firstPage = 3)
            else -> TypePage(model, exploreTypes.first { it.id == name }, onBack = {})
        }
    }

    @Test fun picture() {
        TimeZone.setDefault(TimeZone.getTimeZone("Europe/Istanbul"))
        System.setProperty("robolectric.pixelCopyRenderMode", "hardware")
        val tall = mapOf("sleep_session" to 1420, "workout" to 1560, "heart_rate" to 1290, "steps" to 915)[name] ?: 915
        RuntimeEnvironment.setQualifiers("w412dp-h${tall}dp-${if (look == "dark") "night" else "notnight"}-420dpi")
        val packages = RuntimeEnvironment.getApplication().packageManager
        shadowOf(packages).installPackage(PackageInfo().apply {
            packageName = "com.example.watch"
            applicationInfo = ApplicationInfo().apply { packageName = "com.example.watch"; name = "Watch"; nonLocalizedLabel = "Watch app" }
        })
        val model = ExploreModel(SampleReader(File(System.getenv("PULS_SAMPLE_RECORDS")!!)))
        val tab = when (name) { "export" -> Tab.EXPORT; "connections", "server" -> Tab.CONNECTIONS; "welcome", "health" -> null; else -> Tab.EXPLORE }
        screen.setContent {
            Phone(look) {
                Surface(color = MaterialTheme.colorScheme.background) {
                    Column(Modifier.padding(top = 28.dp)) {
                        Box(Modifier.weight(1f)) { Page(model) }
                        if (tab != null) NavigationBar(windowInsets = androidx.compose.foundation.layout.WindowInsets(0.dp)) {
                            for (one in Tab.entries) NavigationBarItem(one == tab, {}, { Icon(painterResource(one.icon), null) }, label = { Text(stringResource(one.label)) })
                        }
                    }
                }
            }
        }
        settle()
        if (name == "list" || name == "tiles") { screen.onNodeWithText("Heart").performClick(); settle() }
        File(System.getenv("PULS_PICTURES")!!).apply { mkdirs() }.let { File(it, "$name-$look.png") }.outputStream().use {
            screen.onRoot().captureToImage().asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, it)
        }
    }

    private fun settle() {
        val spinner = SemanticsMatcher.keyIsDefined(SemanticsProperties.ProgressBarRangeInfo)
        repeat(3) {
            Thread.sleep(150)
            screen.waitUntil(20_000) { screen.onAllNodes(spinner).fetchSemanticsNodes().isEmpty() }
            screen.waitForIdle()
        }
    }

    companion object {
        @JvmStatic
        @ParameterizedRobolectricTestRunner.Parameters(name = "{0} {1}")
        fun pages() = System.getenv("PULS_PAGES")!!.split(",").flatMap { page -> LOOKS.map { arrayOf(page, it) } }
    }
}

private val LOOKS = System.getenv("PULS_LOOKS")?.split(",") ?: listOf("light", "dark")

@Composable private fun tiles(model: ExploreModel) = ExplorePage(model, tiles = true) {}

/** What Android makes of a green and a rose wallpaper. */
@Composable private fun Phone(look: String, content: @Composable () -> Unit) = androidx.compose.runtime.CompositionLocalProvider(
  com.pulshealth.app.ui.LocalPhoneColors provides when (look) {
    "green" -> lightColorScheme(primary = androidx.compose.ui.graphics.Color(0xFF446732), onPrimary = androidx.compose.ui.graphics.Color(0xFFFFFFFF), primaryContainer = androidx.compose.ui.graphics.Color(0xFFC4EFAB), onPrimaryContainer = androidx.compose.ui.graphics.Color(0xFF2D4F1D), secondaryContainer = androidx.compose.ui.graphics.Color(0xFFD8E7CB), onSecondaryContainer = androidx.compose.ui.graphics.Color(0xFF3E4A36), background = androidx.compose.ui.graphics.Color(0xFFEDEFE5), surface = androidx.compose.ui.graphics.Color(0xFFEDEFE5), onSurface = androidx.compose.ui.graphics.Color(0xFF191D16), onSurfaceVariant = androidx.compose.ui.graphics.Color(0xFF43483E), surfaceContainer = androidx.compose.ui.graphics.Color(0xFFF8FAF0), surfaceContainerHigh = androidx.compose.ui.graphics.Color(0xFFF8FAF0), outlineVariant = androidx.compose.ui.graphics.Color(0xFFC3C8BB), error = androidx.compose.ui.graphics.Color(0xFFBA1A1A))
    "rose" -> lightColorScheme(primary = androidx.compose.ui.graphics.Color(0xFF8C4A5D), onPrimary = androidx.compose.ui.graphics.Color(0xFFFFFFFF), primaryContainer = androidx.compose.ui.graphics.Color(0xFFFFD9E1), onPrimaryContainer = androidx.compose.ui.graphics.Color(0xFF703346), secondaryContainer = androidx.compose.ui.graphics.Color(0xFFFFD9E1), onSecondaryContainer = androidx.compose.ui.graphics.Color(0xFF5B3F46), background = androidx.compose.ui.graphics.Color(0xFFFBEAEC), surface = androidx.compose.ui.graphics.Color(0xFFFBEAEC), onSurface = androidx.compose.ui.graphics.Color(0xFF22191B), onSurfaceVariant = androidx.compose.ui.graphics.Color(0xFF514346), surfaceContainer = androidx.compose.ui.graphics.Color(0xFFFFF8F8), surfaceContainerHigh = androidx.compose.ui.graphics.Color(0xFFFFF8F8), outlineVariant = androidx.compose.ui.graphics.Color(0xFFD6C2C5), error = androidx.compose.ui.graphics.Color(0xFFBA1A1A))
    else -> null
  },
) { PulsTheme(content) }

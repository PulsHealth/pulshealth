package com.pulshealth.app.explore

import android.content.pm.ApplicationInfo
import android.content.pm.PackageInfo
import android.graphics.Bitmap
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import com.pulshealth.app.ui.PulsTheme
import java.io.File
import java.util.TimeZone
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.ParameterizedRobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Draws the pages with an invented person's data, without a phone:
 * `PULS_SAMPLE_RECORDS=<file> PULS_PICTURES=<folder> ./gradlew :app:testDebugUnitTest --tests '*PicturesTest*'`
 */
@RunWith(ParameterizedRobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], application = android.app.Application::class)
class PicturesTest(private val name: String, private val mode: String) {
    @get:Rule val screen = createComposeRule()

    @Before
    fun setUp() {
        assumeTrue(System.getenv("PULS_SAMPLE_RECORDS") != null)
        TimeZone.setDefault(TimeZone.getTimeZone("America/New_York"))
        System.setProperty("robolectric.pixelCopyRenderMode", "hardware")
    }

    @Test
    fun picture() {
        val tall = if (name == "list" || name == "start") 915 else 1500
        RuntimeEnvironment.setQualifiers("w412dp-h${tall}dp-${if (mode == "dark") "night" else "notnight"}-420dpi")
        val file = File(System.getenv("PULS_SAMPLE_RECORDS")!!)
        val reader = if (name == "start") SampleReader(file, emptySet()) else SampleReader(file)
        val packages = RuntimeEnvironment.getApplication().packageManager
        shadowOf(packages).installPackage(
            PackageInfo().apply {
                packageName = "com.example.watch"
                applicationInfo = ApplicationInfo().apply { packageName = "com.example.watch"; name = "Watch"; nonLocalizedLabel = "Watch app" }
            },
        )
        val model = ExploreModel(reader)
        screen.setContent {
            PulsTheme {
                Surface(color = MaterialTheme.colorScheme.background) {
                    val type = exploreTypes.find { it.id == name }
                    if (type == null) ExplorePage(model) {} else TypePage(model, type, onBack = {})
                }
            }
        }
        settle()
        if (name == "list") {
            screen.onNodeWithText("Heart").performClick()
            settle()
        }
        val folder = File(System.getenv("PULS_PICTURES") ?: "build/pictures").apply { mkdirs() }
        File(folder, "$name-$mode.png").outputStream().use {
            screen.onRoot().captureToImage().asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, it)
        }
    }

    /** Until every card has its data. */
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
        fun pages() = listOf(
            "start", "list", "steps", "heart_rate", "weight", "blood_pressure", "nutrition_protein", "sleep_session", "workout",
            "vo2_max", "distance",
        ).flatMap { listOf(arrayOf(it, "light"), arrayOf(it, "dark")) }
    }
}

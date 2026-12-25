package com.pulshealth.app.export

import android.graphics.Bitmap
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.navigation.compose.rememberNavController
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.types.commonTypes
import com.pulshealth.app.ui.PulsTheme
import com.pulshealth.core.RecordType
import com.pulshealth.core.export.CsvLayout
import com.pulshealth.core.export.ExportDataset
import com.pulshealth.core.export.ExportIssue
import com.pulshealth.core.export.ExportProgress
import com.pulshealth.core.export.ExportResult
import java.io.File
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.ParameterizedRobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Opens the export pages without a phone, and draws them into `app/build/pictures`. */
@RunWith(ParameterizedRobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36])
class ExportPicturesTest(private val look: String) {
    @get:Rule val screen = createComposeRule()

    private val model get() = (RuntimeEnvironment.getApplication() as PulsHealthApp).export

    private fun picture(name: String, page: @Composable () -> Unit) {
        RuntimeEnvironment.setQualifiers("w412dp-h915dp-${if (look == "dark") "night" else "notnight"}-420dpi")
        screen.setContent { PulsTheme { Surface(Modifier.fillMaxSize()) { page() } } }
        screen.waitForIdle()
        val file = File("build/pictures", "$name-$look.png").apply { parentFile!!.mkdirs() }
        file.outputStream().use {
            screen.onRoot().captureToImage().asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, it)
        }
    }

    private fun choose() = model.change {
        copy(
            types = commonTypes.toSet() + RecordType.WORKOUT, routes = true, workoutDetails = true,
            aggregates = mapOf(
                RecordType.STEPS to setOf(Amount.DAILY_SUM, Amount.HOURLY_SUM), RecordType.HEART_RATE to setOf(Amount.DAILY_AVERAGE),
            ),
        )
    }

    private val complete = ExportResult(
        files = listOf("samples", "workouts", "aggregates", "manifest").map { File("$it.csv") },
        zippedFiles = emptyList(),
        rows = mapOf(ExportDataset.SAMPLES to 48_213, ExportDataset.WORKOUTS to 31, ExportDataset.AGGREGATES to 780),
        bytes = 6_412_000, unzippedBytes = 6_412_000, failures = emptyList(), warnings = emptyList(), onlySince = null, duration = 21_400,
    )

    private fun finished(result: ExportResult) = ExportModel.State.Finished(result, model.draft)

    @Test fun nothingChosen() = picture("30-export") { ChoosingScreen(model, rememberNavController()) }

    @Test fun chosen() {
        choose()
        picture("31-export-chosen") { ChoosingScreen(model, rememberNavController()) }
    }

    @Test fun samples() {
        choose()
        picture("32-export-samples") { SamplesPicker(model) {} }
    }

    @Test fun aggregates() {
        choose()
        picture("33-export-aggregates") { AggregatesPicker(model.draft, {}, {}) }
    }

    @Test fun workouts() {
        choose()
        picture("34-export-workouts") { WorkoutsScreen(model) {} }
    }

    @Test fun options() = picture("35-export-options") { OptionsScreen(model) {} }

    @Test fun summaryNeedsAggregates() {
        model.change { copy(types = setOf(RecordType.STEPS), csv = csv.copy(layout = CsvLayout.DAILY_SUMMARY)) }
        picture("36-export-summary") { ChoosingScreen(model, rememberNavController()) }
    }

    @Test fun complete() {
        choose()
        picture("38-export-complete") { FinishedScreen(model, finished(complete), rememberNavController()) }
    }

    @Test fun incomplete() {
        val result = complete.copy(
            onlySince = 1_764_000_000_000,
            failures = listOf(ExportIssue(ExportIssue.Kind.NO_ACCESS, RecordType.HEART_RATE.wire)),
            warnings = listOf(ExportIssue(ExportIssue.Kind.MAPS_NOT_ALLOWED, count = 12)),
        )
        picture("39-export-incomplete") { FinishedScreen(model, finished(result), rememberNavController()) }
    }

    @Test fun details() {
        choose()
        picture("40-export-details") { DetailsScreen(finished(complete)) {} }
    }

    @Test fun running() {
        // The bar never rests, so the clock stands still for the picture.
        screen.mainClock.autoAdvance = false
        picture("37-export-running") {
            RunningScreen(model, ExportProgress(ExportProgress.Phase.SAMPLES, RecordType.HEART_RATE.wire, 31_204, 4_100_000))
        }
    }

    companion object {
        @JvmStatic
        @ParameterizedRobolectricTestRunner.Parameters(name = "{0}")
        fun looks() = listOf("dark", "light")
    }
}

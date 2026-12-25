package com.pulshealth.app

import android.graphics.Bitmap
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onRoot
import com.pulshealth.app.connections.ConnectForm
import com.pulshealth.app.connections.FILE_REQUEST
import com.pulshealth.app.export.Amount
import com.pulshealth.app.requests.AskDestination
import com.pulshealth.app.requests.AskLink
import com.pulshealth.app.requests.AskScreen
import com.pulshealth.app.requests.Destination
import com.pulshealth.app.requests.FileAnswer
import com.pulshealth.app.requests.FileAnswerScreen
import com.pulshealth.app.ui.PulsTheme
import com.pulshealth.core.Asked
import com.pulshealth.core.FileRequest
import com.pulshealth.core.PairingCode
import com.pulshealth.core.RecordType
import com.pulshealth.core.RequestLink
import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.export.ExportDataset
import com.pulshealth.core.export.ExportFormat
import com.pulshealth.core.export.ExportIssue
import com.pulshealth.core.export.ExportResult
import com.pulshealth.sync.Server
import com.pulshealth.sync.SyncController.CanAsk
import java.io.File
import java.time.LocalDate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.ParameterizedRobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Opens the pages for asking and for answering without a phone, and draws them into `app/build/pictures`. */
@RunWith(ParameterizedRobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36])
class RequestsPicturesTest(private val look: String) {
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

    private fun server(id: Long, url: String, name: String?) = Server(id, url, PairingCode.OWNER, name, emptySet(), maps = false, from = null, paused = false)
    private val home = server(1, "https://puls.home.example", "Home")
    private val servers = listOf(home, server(2, "https://coach.example.org", null))
    private val types = setOf(RecordType.STEPS, RecordType.HEART_RATE, RecordType.SLEEP_SESSION, RecordType.ELEVATION_GAINED)

    private fun choose() = app.ask.apply {
        answers = mapOf(1L to CanAsk.YES, 2L to CanAsk.NOT_OWNER)
        name.setTextAndPlaceCursorAtEnd("Sam")
        message.setTextAndPlaceCursorAtEnd("For your training plan")
    }

    private fun ask(name: String) = picture(name) { AskScreen(app, servers, {}, {}, {}, {}, {}) }

    @Test fun sync() {
        val ask = choose()
        ask.change(ask.draft.copy(types = types))
        assertEquals(Destination.Own(home), ask.destination(servers))
        assertNull(ask.misfit(Destination.Own(home)))
        assertNotNull(ask.misfit(Destination.PulsHealth))
        ask("41-request-data")
    }

    @Test fun once() {
        val ask = choose()
        ask.once = true
        ask.choose(Destination.AFile)
        ask.change(ask.draft.copy(types = types - RecordType.ELEVATION_GAINED, aggregates = mapOf(RecordType.STEPS to setOf(Amount.DAILY_SUM))))
        ask.change(ask.draft.copy(firstDay = LocalDate.of(2026, 11, 25), lastDay = LocalDate.of(2026, 12, 24)))
        ask("42-request-a-file")
        // December has not been whole, and November was not asked for from its first day.
        val monthly = ask.draft.copy(aggregates = mapOf(RecordType.STEPS to setOf(Amount.MONTHLY_SUM)))
        ask.change(monthly)
        assertNotNull(ask.misfit(Destination.AFile))
        ask.change(monthly.copy(firstDay = LocalDate.of(2026, 11, 1)))
        assertNull(ask.misfit(Destination.AFile))
        ask.change(ask.draft.copy(types = RecordType.entries.toSet()))
        assertNotNull(ask.misfit(Destination.AFile))
    }

    @Test fun destination() {
        choose()
        picture("43-request-destination") { AskDestination(app, servers, {}, {}) }
    }

    @Test fun link() {
        val code = PairingCode("https://puls.home.example", "0".repeat(64), PairingCode.OWNER)
        val link = RequestLink(code, types, emptyList(), false, "Sam", "For your training plan").setup()
        picture("44-request-link") { AskLink(link) {} }
    }

    private fun fileLink(to: String?) = FileRequest.link(
        Asked.records(RecordType.WEIGHT) + Asked.records(RecordType.SLEEP_SESSION) + Asked.records(RecordType.STEPS) +
            Asked.values(RecordType.STEPS, AggregateFunction.SUM, AggregateUnit.DAY) +
            Asked.values(RecordType.HEART_RATE, AggregateFunction.AVERAGE, AggregateUnit.HOUR),
        LocalDate.now().minusDays(30), LocalDate.now().minusDays(1), ExportFormat.CSV, to, "Sam", "For your training plan",
    )!!

    private fun answer(to: String? = null): FileAnswer {
        val form = ConnectForm()
        assertEquals(FILE_REQUEST, form.open(app, fileLink(to)))
        assertNull(form.open(app, "puls://request?data=x"))
        assertNotNull(form.error)
        return form.fileAnswer!!
    }

    private fun result(failures: List<ExportIssue> = emptyList()) = ExportResult(
        listOf(File("puls-export.zip")), listOf("a", "b"), mapOf(ExportDataset.SAMPLES to 4_213L), 52_000, 410_000, failures, emptyList(), null, 900,
    )

    private fun answer(name: String, to: String? = null, phase: FileAnswer.Phase = FileAnswer.Phase.Asking) {
        val answer = answer(to).also { it.phase = phase }
        picture(name) { FileAnswerScreen(answer) {} }
    }

    @Test fun file() = answer("45-file-request")
    @Test fun fileForAServer() = answer("46-file-request-to-a-server", "https://study.example.org/requests")
    @Test fun ready() = answer("47-file-ready", phase = FileAnswer.Phase.Ready(result()))
    @Test fun missing() = answer(
        "48-file-with-something-missing", "https://study.example.org/requests",
        FileAnswer.Phase.Ready(result(listOf(ExportIssue(ExportIssue.Kind.NO_ACCESS, RecordType.WEIGHT.wire)))),
    )
    @Test fun sent() = answer("49-file-sent", "https://study.example.org/requests", FileAnswer.Phase.Sent("R-2041"))

    companion object {
        @JvmStatic
        @ParameterizedRobolectricTestRunner.Parameters(name = "{0}")
        fun looks() = listOf("dark", "light")
    }
}

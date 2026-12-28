package com.pulshealth.app.requests

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.core.FileRequest
import com.pulshealth.core.FileSender
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.RecordType
import com.pulshealth.core.export.CsvOptions
import com.pulshealth.core.export.ExportQuery
import com.pulshealth.core.export.ExportReader
import com.pulshealth.core.export.ExportResult
import com.pulshealth.sync.Exporter
import java.time.ZoneId
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/**
 * A request for a file between opening it and its end. Nothing is read before
 * the person's button, and nothing of a server or its sync is touched.
 */
class FileAnswer(private val app: PulsHealthApp, val request: FileRequest) {
    sealed interface Phase {
        data object Asking : Phase
        data class Making(val rows: Long) : Phase
        data object Sending : Phase
        /** The file is there. [failed]: its address did not confirm it. */
        data class Ready(val result: ExportResult, val failed: Boolean = false) : Phase
        data class Sent(val receipt: String) : Phase
    }

    // Worked out once, so that what is in the file is what was on screen.
    val period: LongRange = request.period(ZoneId.systemDefault())

    /** What the person leaves on. */
    var types by mutableStateOf(request.types.keys.toSet())
    var phase by mutableStateOf<Phase>(Phase.Asking)
        internal set
    var failure by mutableStateOf<Throwable?>(null)
        private set

    /** One for each file, so that sending a file twice leaves one. */
    private var submission = ""
    private var shared = false
    private var job: Job? = null

    private fun query() = ExportQuery(request.selection(types), period.first, period.last + 1, onlyWhole = true, countedFrom = request.firstDay)

    /** [ask] is called with the types to ask the person about first, and [make] is next. */
    fun start(ask: (Set<RecordType>) -> Unit) {
        failure = null
        job = app.mainScope.launch {
            val access = runCatching { app.exporter.access() }.getOrDefault(HealthAccess(emptySet(), background = false, history = false))
            val needed = ExportReader.typesToRead(query().selection, request.format).mapNotNullTo(LinkedHashSet(), RecordType::named)
            val older = !access.history && period.first < System.currentTimeMillis() - THIRTY_DAYS
            if (older || needed.any { it.wire !in access.types }) ask(needed) else make()
        }
    }

    fun make() {
        submission = UUID.randomUUID().toString()
        phase = Phase.Making(0)
        job = app.mainScope.launch {
            try {
                val answer = FileRequest.Answer(request, types, submission)
                val result = app.exporter.export(query(), request.format, CsvOptions(), zipped = true, allowed = null, answer = answer) {
                    if (phase is Phase.Making) phase = Phase.Making(it.rows)
                }
                phase = Phase.Ready(result)
                // The person agreed to send what was asked for. Less than that is for them to decide.
                if (request.destination != null && result.isComplete && result.warnings.isEmpty()) send()
            } catch (e: Exception) {
                phase = Phase.Asking
                if (e !is CancellationException) failure = e
            }
        }
    }

    fun send() {
        val ready = phase as? Phase.Ready ?: return
        val address = request.destination ?: return
        phase = Phase.Sending
        job = app.mainScope.launch {
            phase = try {
                val receipt = FileSender().send(ready.result.files.single(), address, request.id, submission)
                Exporter.deleteFiles(app, Exporter.Folder.REQUESTS)
                Phase.Sent(receipt)
            } catch (_: FileSender.NotConfirmed) {
                ready.copy(failed = true)
            } catch (_: CancellationException) {
                // It may have arrived in the last moment.
                ready.copy(failed = true)
            }
        }
    }

    fun stop() {
        job?.cancel()
    }

    /** The app it was given to may still be reading it, so it stays for the clean-up. */
    fun wasShared() {
        shared = true
    }

    /** Back to the question, without the file. */
    fun delete() {
        Exporter.deleteFiles(app, Exporter.Folder.REQUESTS)
        shared = false
        phase = Phase.Asking
    }

    fun close() {
        stop()
        if (!shared && phase !is Phase.Asking) Exporter.deleteFiles(app, Exporter.Folder.REQUESTS)
    }

    private companion object {
        const val THIRTY_DAYS = 30L * 86_400_000
    }
}

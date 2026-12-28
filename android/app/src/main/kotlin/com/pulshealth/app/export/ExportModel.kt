package com.pulshealth.app.export

import android.content.ClipData
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.os.Environment
import android.provider.MediaStore
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.FileProvider
import androidx.core.content.edit
import com.pulshealth.app.R
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.RecordType
import com.pulshealth.core.WorkoutRoute
import com.pulshealth.core.export.CsvDates
import com.pulshealth.core.export.CsvLayout
import com.pulshealth.core.export.CsvOptions
import com.pulshealth.core.export.ExportProgress
import com.pulshealth.core.export.ExportResult
import com.pulshealth.sync.Exporter
import java.io.File
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The Export tab: what is chosen, the export that runs and the files that wait
 * to be shared. It outlives the pages, so an export goes on under another tab.
 */
class ExportModel(private val context: Context, private val exporter: Exporter) {
    sealed interface State {
        data object Choosing : State
        data class Running(val progress: ExportProgress) : State
        data class Finished(val result: ExportResult, val draft: ExportDraft) : State
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val options = context.getSharedPreferences("export", Context.MODE_PRIVATE)
    private var job: Job? = null

    /** The types the person has answered about since the app started. No is an answer, so it isn't asked twice. */
    private var asked = emptySet<RecordType>()
    private var askedForHistory = false

    var draft by mutableStateOf(ExportDraft(csv = savedOptions(), zipped = options.getBoolean("zipped", false)))
        private set
    var state by mutableStateOf<State>(State.Choosing)
        private set

    /** How the last export ended when it left no files. */
    var ending by mutableStateOf<Throwable?>(null)
        private set

    /** Null until it was tried. */
    var saved by mutableStateOf<Boolean?>(null)
        private set

    fun change(edit: ExportDraft.() -> ExportDraft) {
        draft = draft.edit()
        options.edit {
            putBoolean("zipped", draft.zipped)
            putString("layout", draft.csv.layout.wire)
            putString("dates", draft.csv.dates.wire)
            putBoolean("names", draft.csv.readableNames)
            putBoolean("ids", draft.csv.recordIDs)
            putBoolean("sources", draft.csv.sourceDetails)
            putBoolean("metadata", draft.csv.metadata)
            putInt("rows", draft.csv.rowsPerFile ?: 0)
        }
    }

    private fun savedOptions() = CsvOptions(
        // A daily summary needs aggregates, and none are chosen at first.
        layout = CsvLayout.entries.find { it.wire == options.getString("layout", null) && it != CsvLayout.DAILY_SUMMARY }
            ?: CsvLayout.DATASETS,
        dates = CsvDates.entries.find { it.wire == options.getString("dates", null) } ?: CsvDates.UNIX,
        readableNames = options.getBoolean("names", false),
        recordIDs = options.getBoolean("ids", true),
        sourceDetails = options.getBoolean("sources", false),
        metadata = options.getBoolean("metadata", false),
        rowsPerFile = options.getInt("rows", 0).takeIf { it > 0 },
    )

    fun clearSelection() = change {
        copy(types = emptySet(), aggregates = emptyMap(), routes = false, workoutDetails = false)
    }

    /**
     * Create Export. [ask] is called with the types the person should be asked
     * about first, and [askMap] with a workout; [start] is next in both cases.
     */
    fun create(offered: Set<RecordType>, ask: (Set<RecordType>) -> Unit, askMap: (String) -> Unit) {
        scope.launch {
            val access = runCatching { exporter.access() }.getOrDefault(HealthAccess(emptySet(), background = false, history = false))
            val missing = draft.typesToRead().filter { it in offered && it.wire !in access.types && it !in asked }
            val start = draft.start()
            val older = !access.history && !askedForHistory && (start == null || start < System.currentTimeMillis() - THIRTY_DAYS)
            if (missing.isNotEmpty() || older) {
                ask(missing.toSet().ifEmpty { draft.typesToRead() })
            } else {
                askAboutMap(askMap)
            }
        }
    }

    /** After Android's screen, whatever the answer was. */
    fun answered(askMap: (String) -> Unit) {
        asked = asked + draft.typesToRead()
        askedForHistory = true
        scope.launch { askAboutMap(askMap) }
    }

    private suspend fun askAboutMap(askMap: (String) -> Unit) {
        val query = draft.query()
        val workout = if (!query.selection.routes) null
        else runCatching { exporter.workoutToAsk(query.start, query.end) }.getOrNull()
        if (workout == null) start(null) else askMap(workout)
    }

    fun start(allowed: WorkoutRoute?) {
        if (job?.isActive == true) return
        val draft = draft
        ending = null
        saved = null
        state = State.Running(ExportProgress())
        job = scope.launch {
            state = try {
                val result = exporter.export(draft.query(), draft.format, draft.csv, draft.zipped, allowed) { progress ->
                    if (state is State.Running) state = State.Running(progress)
                }
                State.Finished(result, draft)
            } catch (e: Exception) {
                ending = e
                State.Choosing
            }
        }
    }

    fun cancel() {
        job?.cancel(CancellationException())
    }

    /** New Export: the files go, and after a complete export the choice does too. */
    fun discard() {
        val finished = state as? State.Finished ?: return
        state = State.Choosing
        if (finished.result.isComplete) clearSelection()
        scope.launch(Dispatchers.IO) { Exporter.deleteFiles(context, Exporter.Folder.EXPORTS) }
    }

    fun shareIntent(result: ExportResult): Intent = context.shareIntent(result.files)

    fun save(result: ExportResult) {
        scope.launch {
            saved = withContext(Dispatchers.IO) { runCatching { saveToDownloads(result.files) }.isSuccess }
        }
    }

    private fun saveToDownloads(files: List<File>) {
        val folder = listOfNotNull(
            Environment.DIRECTORY_DOWNLOADS, "PulsHealth",
            files.first().name.split("-").take(4).joinToString("-").takeIf { files.size > 1 },
        ).joinToString("/")
        val resolver = context.contentResolver
        val written = mutableListOf<android.net.Uri>()
        try {
            for (file in files) {
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
                    put(MediaStore.MediaColumns.MIME_TYPE, mimeType(file))
                    put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
                val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values) ?: throw IOException("no place in Downloads")
                written += uri
                resolver.openOutputStream(uri).use { out -> file.inputStream().use { it.copyTo(out ?: throw IOException("can't write")) } }
            }
            val done = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
            written.forEach { resolver.update(it, done, null, null) }
        } catch (e: Exception) {
            written.forEach { resolver.delete(it, null, null) }
            throw e
        }
    }

    private companion object {
        const val THIRTY_DAYS = 30L * 86_400_000
    }
}

/** Hands files to the app the person picks, which may read these and nothing else. */
internal fun Context.shareIntent(all: List<File>): Intent {
    val files = all.map { FileProvider.getUriForFile(this, "$packageName.exports", it) }
    val intent = if (files.size == 1) {
        Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, files.single())
    } else {
        Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, ArrayList(files))
    }
    intent.type = all.map(::mimeType).distinct().singleOrNull() ?: "*/*"
    // The permission to read goes with the clip, to the app the person picks.
    intent.clipData = ClipData.newRawUri(null, files.first()).apply { files.drop(1).forEach { addItem(ClipData.Item(it)) } }
    intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    return Intent.createChooser(intent, getString(R.string.export_share))
}

private fun mimeType(file: File) = when (file.extension) {
    "csv" -> "text/csv"
    "json" -> "application/json"
    "zip" -> "application/zip"
    // Android has no type for .jsonl, and would add an ending of its own to a text.
    else -> "application/octet-stream"
}

package com.pulshealth.core.export

import com.pulshealth.core.Sender
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.time.Instant
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.UUID
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

/** One export to files: reads, writes, adds the manifest and zips. */
class ExportRun(
    private val source: ExportSource,
    private val vocabulary: ExportVocabulary,
    private val query: ExportQuery,
    private val files: ExportFiles,
    private val appName: (String) -> String = { it },
    private val onProgress: (ExportProgress) -> Unit = {},
) {
    private val name = "puls-export-" + DateTimeFormatter.ofPattern("uuuuMMdd-HHmmss", Locale.ROOT)
        .withZone(query.zone).format(Instant.ofEpochMilli(query.now))

    /** The files, or an exception and none. */
    suspend fun run(): ExportResult = try {
        write()
    } catch (e: Throwable) {
        files.directory.deleteRecursively()
        throw e
    }

    private suspend fun write(): ExportResult {
        val began = System.nanoTime()
        val writer = when (files.format) {
            ExportFormat.CSV -> CsvWriter(query, files, name, vocabulary, appName)
            else -> {
                // An ID of this export's own: the files are not this phone's sync.
                val sender = Sender(UUID.randomUUID().toString(), files.clientVersion, query.zone.id)
                JsonWriter(files.directory, name, files.format, sender)
            }
        }
        val outcome = ExportReader(source, vocabulary, query, writer, onProgress).read()
        report(ExportProgress.Phase.FINISHING, writer)
        val written = writing { writer.finish() }
        if (writer.rows.isEmpty()) {
            throw if (outcome.failures.isEmpty()) ExportException.NothingFound()
            else ExportException.NothingRead(outcome.failures)
        }
        val manifest = File(files.directory, "$name-manifest.json")
        val batches = (writer as? JsonWriter)?.batches ?: 0
        writing { manifest.writeText(manifest(query, files, written, writer.rows, batches, vocabulary, outcome)) }
        val all = written.map { it.file } + manifest
        val size = all.sumOf { it.length() }
        val zip = if (files.zipped) {
            report(ExportProgress.Phase.ZIPPING, writer)
            zip(all)
        } else {
            null
        }
        return ExportResult(
            files = if (zip == null) all else listOf(zip),
            zippedFiles = if (zip == null) emptyList() else all.map { it.name },
            rows = writer.rows.toMap(),
            bytes = zip?.length() ?: size,
            unzippedBytes = size,
            failures = outcome.failures, warnings = outcome.warnings, onlySince = outcome.onlySince,
            duration = (System.nanoTime() - began) / 1_000_000,
        )
    }

    private fun report(phase: ExportProgress.Phase, writer: FileWriter) =
        onProgress(ExportProgress(phase, null, writer.rowCount, writer.bytes))

    private inline fun <T> writing(action: () -> T): T = try {
        action()
    } catch (e: IOException) {
        throw ExportException.NotWritten(e)
    }

    /** A folder of the export's name with all files, which are then deleted. */
    private suspend fun zip(all: List<File>): File {
        val zip = File(files.directory, "$name.zip")
        val context = currentCoroutineContext()
        writing {
            ZipOutputStream(zip.outputStream().buffered()).use { out ->
                for (file in all) {
                    out.putNextEntry(ZipEntry("$name/${file.name}").apply { time = query.now })
                    file.inputStream().use { input -> copy(input, out) { context.ensureActive() } }
                    out.closeEntry()
                }
            }
            all.forEach(File::delete)
        }
        return zip
    }

    private inline fun copy(input: InputStream, out: OutputStream, check: () -> Unit) {
        val buffer = ByteArray(1 shl 16)
        while (true) {
            check()
            val count = input.read(buffer)
            if (count < 0) return
            out.write(buffer, 0, count)
        }
    }
}

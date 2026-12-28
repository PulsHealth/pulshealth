package com.pulshealth.core.export

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.math.BigDecimal
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** One value as one cell, by the rules of the iPhone app's and the server's CSV (`docs/export.md`). */
internal object CsvField {
    fun row(cells: List<String>): String = cells.joinToString(",", postfix = "\n", transform = ::escape)

    fun escape(cell: String): String =
        if (needsQuotes(cell)) "\"" + cell.replace("\"", "\"\"") + "\"" else cell

    private fun needsQuotes(cell: String): Boolean {
        if (cell.isEmpty()) return false
        return cell == "\\." || cell[0].isWhitespace() || cell.any { it == ',' || it == '"' || it == '\n' || it == '\r' }
    }

    /** No exponent and no trailing zeros. */
    fun number(value: Double?): String = when {
        value == null -> ""
        value == Math.rint(value) && Math.abs(value) < 1e15 -> value.toLong().toString()
        !value.isFinite() -> value.toString()
        else -> value.toString().let { if ('E' in it) BigDecimal(it).stripTrailingZeros().toPlainString() else it }
    }
}

internal class CsvClock(private val dates: CsvDates, private val zone: ZoneId) {
    private val dateTime = formatter("uuuu-MM-dd HH:mm:ss")
    private val iso = formatter("uuuu-MM-dd'T'HH:mm:ss.SSSxxx")
    private val day = formatter("uuuu-MM-dd")

    fun moment(time: Long): String = when (dates) {
        CsvDates.UNIX -> time.toString()
        CsvDates.DATE_TIME -> dateTime.format(Instant.ofEpochMilli(time))
        CsvDates.ISO_8601 -> iso.format(Instant.ofEpochMilli(time))
    }

    fun day(time: Long): String = day.format(Instant.ofEpochMilli(time))

    private fun formatter(pattern: String) = DateTimeFormatter.ofPattern(pattern, Locale.ROOT).withZone(zone)
}

/** What a CSV cell looks like, for the example beside each choice in the app. */
fun CsvDates.example(time: Long, zone: ZoneId = ZoneId.systemDefault()): String = CsvClock(this, zone).moment(time)

/**
 * One table, in one file or, when it is split, in several that each repeat the
 * header. A file is open only while something is written to it, because an
 * export can have a table for each of a hundred types.
 */
internal class CsvTable(
    private val directory: File,
    private val stem: String,
    val dataset: ExportDataset?,
    private val columns: List<String>,
    private val rowsPerFile: Int?,
    private val type: String? = null,
) {
    private val finished = mutableListOf<ExportedFile>()
    private val buffer = ByteArrayOutputStream()
    private var file: File? = null
    private var rows = 0L

    /** The bytes it took. */
    fun append(cells: List<String>): Int {
        require(cells.size == columns.size) { "$stem: ${cells.size} cells for ${columns.size} columns" }
        if (rowsPerFile != null && rows >= rowsPerFile) closeFile()
        var line = CsvField.row(cells)
        if (file == null) {
            val part = if (rowsPerFile == null) "" else "-part-%04d".format(Locale.ROOT, finished.size + 1)
            file = File(directory, "$stem$part.csv")
            line = CsvField.row(columns) + line
        }
        val bytes = line.toByteArray()
        buffer.write(bytes)
        rows++
        if (buffer.size() >= 65_536) flush()
        return bytes.size
    }

    fun finish(): List<ExportedFile> {
        closeFile()
        return finished
    }

    private fun closeFile() {
        val file = file ?: return
        flush()
        finished += ExportedFile(file, dataset, rows, type)
        this.file = null
        rows = 0
    }

    private fun flush() {
        FileOutputStream(file!!, true).use(buffer::writeTo)
        buffer.reset()
    }
}

package com.pulshealth.core.export

import com.pulshealth.core.Field
import com.pulshealth.core.FileRequest
import com.pulshealth.core.RecordType
import com.pulshealth.core.SyncEngine
import java.io.File
import java.time.LocalDate
import java.time.ZoneId

enum class ExportFormat(val wire: String) { CSV("csv"), JSON("json"), JSONL("jsonl") }

/** How a CSV export is cut into files. The names are the iPhone app's. */
enum class CsvLayout(val wire: String) {
    DATASETS("datasets"),
    DATA_TYPES("dataTypes"),
    COMBINED("combined"),
    DAILY_SUMMARY("dailySummary"),
}

/** How a CSV export writes a moment. Calendar days are `YYYY-MM-DD` in all of them. */
enum class CsvDates(val wire: String) {
    UNIX("unixMilliseconds"),
    DATE_TIME("dateTime"),
    ISO_8601("iso8601"),
}

data class CsvOptions(
    val layout: CsvLayout = CsvLayout.DATASETS,
    val dates: CsvDates = CsvDates.UNIX,
    /** "Heart rate" instead of `heart_rate`. File names keep the key. */
    val readableNames: Boolean = false,
    /** Workouts keep their ID in any case: their maps and streams refer to it. */
    val recordIDs: Boolean = true,
    val sourceDetails: Boolean = false,
    val metadata: Boolean = false,
    /** Data rows per file; null leaves tables whole. */
    val rowsPerFile: Int? = null,
)

/** What a row is, whatever the format. The names are the iPhone app's. */
enum class ExportDataset(val wire: String, internal val columns: List<String>) {
    SAMPLES("samples", listOf("type", "unit", "uuid", "start", "end", "value", "label", "source")),
    WORKOUTS(
        "workouts",
        listOf("uuid", "activityType", "start", "end", "durationS", "distanceM", "energyKcal", "hasRoute", "availableMetrics"),
    ),
    AGGREGATES(
        "aggregates",
        listOf("type", "func", "intervalValue", "intervalUnit", "deviceFilter", "bucketStart", "bucketEnd", "value", "unit"),
    ),
    // Android records no speed or course with a point: those two stay empty.
    WORKOUT_ROUTES("workout_routes", listOf("workoutUUID", "t", "lat", "lon", "alt", "hAcc", "vAcc", "speed", "course")),
    WORKOUT_SERIES("workout_series", listOf("workoutUUID", "type", "unit", "t", "value")),
}

enum class AggregateFunction(val wire: String) {
    SUM("sum"), AVERAGE("average"), MIN("min"), MAX("max"), LATEST("mostRecent")
}

enum class AggregateUnit(val wire: String) { HOUR("hour"), DAY("day"), WEEK("week"), MONTH("month") }

/** One series of values: a field of a type, summed up per hour, day, week or month. */
data class AggregateSeries(
    val type: String,
    val field: String,
    val function: AggregateFunction,
    val unit: AggregateUnit = AggregateUnit.DAY,
)

internal fun field(type: String, name: String): Field? = RecordType.named(type)?.fields?.find { it.name == name }

/** In the files, which are in English whatever the phone's language: "Heart rate", "Menstruation period". */
internal fun typeName(type: String): String =
    if (type == SyncEngine.WORKOUT) {
        "Workouts"
    } else {
        type.removeSuffix("Record").replace(Regex("(?<=[a-z])[A-Z]")) { " " + it.value.lowercase() }
    }

data class ExportSelection(
    /** Health Connect's type names. */
    val types: Set<String> = emptySet(),
    val aggregates: Set<AggregateSeries> = emptySet(),
    val routes: Boolean = false,
    /** Heart rate, speed, power and cadence during each workout. */
    val workoutDetails: Boolean = false,
) {
    val isEmpty get() = types.isEmpty() && aggregates.isEmpty()
}

/** What an export reads, whatever becomes of it. */
data class ExportQuery(
    val selection: ExportSelection,
    /** Null reads everything there is. */
    val start: Long? = null,
    /** Exclusive; null reads up to now. */
    val end: Long? = null,
    val zone: ZoneId = ZoneId.systemDefault(),
    val now: Long = System.currentTimeMillis(),
    /** Leaves out the week or month that began before [start], which whoever asked for certain days didn't ask for. */
    val onlyWhole: Boolean = false,
    /** Weeks and months count from this day, and by the calendar without it. */
    val countedFrom: LocalDate? = null,
)

/** The files an export is written to. */
data class ExportFiles(
    /** An empty directory of this export's own. */
    val directory: File,
    val format: ExportFormat,
    val csv: CsvOptions = CsvOptions(),
    val zipped: Boolean = false,
    val clientVersion: String = "",
    /** The request these files answer. */
    val answer: FileRequest.Answer? = null,
)

data class ExportProgress(
    val phase: Phase = Phase.PREPARING,
    val type: String? = null,
    val rows: Long = 0,
    val bytes: Long = 0,
) {
    /** [WAITING]: Health Connect limits how much an app may read at a time. */
    enum class Phase { PREPARING, SAMPLES, AGGREGATES, WORKOUTS, WAITING, FINISHING, ZIPPING }
}

/** Something that is missing from the files, or has a caveat. */
data class ExportIssue(val kind: Kind, val type: String? = null, val count: Int = 0, val detail: String? = null) {
    enum class Kind {
        /** The person has not allowed this type. */
        NO_ACCESS,
        NOT_READ,
        /** [count] workouts have a map the person has not allowed. */
        MAPS_NOT_ALLOWED,
        /** Workouts are there, without what this type would add to them. */
        WORKOUTS_WITHOUT,
    }

    /** For the manifest, which is in English like the rest of the files. */
    internal val message
        get() = when (kind) {
            Kind.NO_ACCESS -> "PulsHealth has no access to this type"
            Kind.NOT_READ -> "Health Connect could not be read to the end" + detail?.let { ": $it" }.orEmpty()
            Kind.MAPS_NOT_ALLOWED -> "$count workouts have a map that was not allowed"
            Kind.WORKOUTS_WITHOUT -> "Workouts are without this type: it could not be read" + detail?.let { ": $it" }.orEmpty()
        }
}

data class ExportedFile(
    val file: File,
    /** Null for a file that holds several datasets. */
    val dataset: ExportDataset? = null,
    val rows: Long? = null,
    val type: String? = null,
)

data class ExportResult(
    /** What to hand over: the data files and the manifest, or the one ZIP file. */
    val files: List<File>,
    /** The names inside the ZIP file, when there is one. */
    val zippedFiles: List<String>,
    val rows: Map<ExportDataset, Long>,
    val bytes: Long,
    val unzippedBytes: Long,
    val failures: List<ExportIssue>,
    val warnings: List<ExportIssue>,
    /** Nothing older than this could be read: the person has not allowed older data. */
    val onlySince: Long?,
    val duration: Long,
) {
    val totalRows get() = rows.values.sum()

    /** A file that stops short looks like the file of someone with less data, so this must be shown. */
    val isComplete get() = failures.isEmpty() && onlySince == null
}

/** What reading gave, once all of it is with the [ExportDestination]. */
data class ExportOutcome(
    val failures: List<ExportIssue>,
    val warnings: List<ExportIssue>,
    /** Nothing older than this could be read: the person has not allowed older data. */
    val onlySince: Long?,
)

/** An export that came to nothing. */
sealed class ExportException(message: String, cause: Throwable? = null) : Exception(message, cause) {
    class NothingFound : ExportException("nothing to export")
    class NothingRead(val issues: List<ExportIssue>) : ExportException("nothing could be read")

    /** The files could not be written, or a server did not take them. */
    class NotWritten(cause: Throwable) : ExportException("the export could not be written", cause)
    class SummaryTooLarge : ExportException("too many values for a daily summary")
}

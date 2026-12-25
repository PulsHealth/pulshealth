package com.pulshealth.core.export

import com.pulshealth.core.HealthRecord
import com.pulshealth.core.Reading
import com.pulshealth.core.ReadingValue
import com.pulshealth.core.Sender
import com.pulshealth.core.SyncEngine
import com.pulshealth.core.Upload
import com.pulshealth.core.UploadEncoder
import com.pulshealth.core.WorkoutRoute
import com.pulshealth.core.splitIntoUploads
import java.io.File
import java.io.FileOutputStream
import java.math.BigDecimal
import java.math.MathContext
import java.util.TreeMap
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** What was measured during one workout. */
data class WorkoutMeasurement(
    val workoutID: String,
    val metric: ExportMetric,
    /** Distance and energy: one total. */
    val total: Double? = null,
    /** Everything else: each reading, when details were asked for. */
    val points: List<Pair<Long, Double>> = emptyList(),
)

/**
 * Where an export goes, page by page: it is never whole in memory. Called in
 * turn, never twice at once. What it throws ends the export.
 */
interface ExportDestination {
    /** Whether [measurements] are wanted for each workout even without details. */
    val takesWorkoutTotals: Boolean get() = false

    suspend fun records(records: List<HealthRecord>)

    /** Records that were read for a workout, and are not in the export themselves. */
    suspend fun workoutRecords(records: List<HealthRecord>)

    suspend fun measurements(measurements: List<WorkoutMeasurement>) = Unit

    suspend fun routes(routes: List<WorkoutRoute>)

    suspend fun aggregates(buckets: List<AggregateBucket>)

    /** For the person to see: rows and bytes so far. */
    val rowCount: Long
    val bytes: Long
}

internal abstract class FileWriter : ExportDestination {
    val rows = TreeMap<ExportDataset, Long>()
    override var bytes = 0L
        protected set
    override val rowCount get() = rows.values.sum()

    protected fun count(dataset: ExportDataset, rows: Int) {
        if (rows > 0) this.rows.merge(dataset, rows.toLong(), Long::plus)
    }

    abstract fun finish(): List<ExportedFile>
}

/** From the unit a record is read in to the metric's, without 57 % becoming 0.5700000000000001. */
internal fun ExportMetric.convert(value: Double): Double =
    if (scale == 1.0 || !value.isFinite()) value
    else BigDecimal(value * scale).round(MathContext(15)).toDouble()

/**
 * JSON and JSONL: the uploads that would have gone to a server, as
 * `docs/protocol/records.md` has them, so nothing about a record is left out
 * and a file can be sent to one later. Aggregates are in pieces of their own,
 * whose header has an `aggregateCount`; those a server does not take.
 */
internal class JsonWriter(
    private val directory: File,
    private val name: String,
    private val format: ExportFormat,
    private val sender: Sender,
) : FileWriter() {
    private val file = File(directory, "$name.${format.wire}")
    private val out by lazy { FileOutputStream(file).buffered(65_536) }
    private var started = false
    var batches = 0
        private set

    override suspend fun records(records: List<HealthRecord>) {
        write(records)
        val (workouts, others) = records.partition { it.type == SyncEngine.WORKOUT }
        count(ExportDataset.WORKOUTS, workouts.size)
        count(ExportDataset.SAMPLES, others.sumOf { maxOf(1, it.readings.size) })
    }

    override suspend fun workoutRecords(records: List<HealthRecord>) {
        write(records)
        count(ExportDataset.WORKOUT_SERIES, records.sumOf { it.readings.size })
    }

    override suspend fun routes(routes: List<WorkoutRoute>) {
        write(routes = routes)
        count(ExportDataset.WORKOUT_ROUTES, routes.sumOf { it.points.size })
    }

    override suspend fun aggregates(buckets: List<AggregateBucket>) {
        if (buckets.isEmpty()) return
        batches++
        line(
            buildJsonObject {
                put("recordsVersion", 1)
                put("deviceID", sender.deviceID)
                put("clientVersion", sender.clientVersion)
                put("reason", REASON)
                put("timeZoneID", sender.timeZoneID)
                put("aggregateCount", buckets.size)
            }.toString(),
        )
        for (bucket in buckets) {
            val aggregate = buildJsonObject {
                put("type", bucket.metric.key)
                put("func", bucket.function.wire)
                put("intervalValue", 1)
                put("intervalUnit", bucket.unit.wire)
                put("deviceFilter", ALL_DEVICES)
                put("bucketStart", bucket.start)
                put("bucketEnd", bucket.end)
                put("value", bucket.value?.let(::JsonPrimitive) ?: JsonNull)
                put("unit", bucket.metric.unit)
            }
            line(JsonObject(mapOf("aggregate" to aggregate)).toString())
        }
        count(ExportDataset.AGGREGATES, buckets.size)
    }

    override fun finish(): List<ExportedFile> {
        if (!started) return emptyList()
        if (format == ExportFormat.JSON) raw("\n]\n")
        out.close()
        return listOf(ExportedFile(file))
    }

    private fun write(records: List<HealthRecord> = emptyList(), routes: List<WorkoutRoute> = emptyList()) {
        for (upload in splitIntoUploads(records, routes, emptyList())) {
            batches++
            // Compact JSON escapes line breaks, so each line is one object.
            UploadEncoder.encode(upload, sender, REASON).lineSequence().filter { it.isNotEmpty() }.forEach(::line)
        }
    }

    private fun line(json: String) {
        when {
            format == ExportFormat.JSONL -> raw("$json\n")
            started -> raw(",\n$json")
            else -> raw("[\n$json")
        }
        started = true
    }

    private fun raw(text: String) {
        val data = text.toByteArray()
        out.write(data)
        bytes += data.size
    }

    private companion object {
        const val REASON = "export"
    }
}

internal const val ALL_DEVICES = "all"

/**
 * CSV: one row per reading, with the columns of the iPhone app. A type is
 * named by what it measures (`heart_rate`), because one record of Health
 * Connect can hold several measurements.
 */
internal class CsvWriter(
    private val query: ExportQuery,
    private val files: ExportFiles,
    private val name: String,
    private val vocabulary: ExportVocabulary,
    /** An app's name for its package, or the package when it has none. */
    private val appName: (String) -> String,
) : FileWriter() {
    private val options = files.csv
    override val takesWorkoutTotals = true
    private val clock = CsvClock(options.dates, query.zone)
    private val tables = LinkedHashMap<String, CsvTable>()
    private val names = HashMap<String, String>()

    /** They wait for their distance, energy and streams, which are read later. */
    private val workouts = LinkedHashMap<String, Workout>()

    private class Workout(val record: HealthRecord) {
        var distance: Double? = null
        var energy: Double? = null
        var hasRoute = false
        val metrics = sortedSetOf<String>()
    }

    private val summary = TreeMap<Pair<Long, Long>, HashMap<String, String>>(compareBy({ it.first }, { it.second }))
    private val summaryColumns = sortedMapOf<String, String>()
    private var summaryValues = 0

    private val details = buildList {
        if (options.sourceDetails) addAll(listOf("sourceBundleID", "device", "deviceType", "method"))
        if (options.metadata) add("metadata")
    }

    private val columns: Map<ExportDataset, List<String>> = ExportDataset.entries.associateWith { dataset ->
        when (dataset) {
            ExportDataset.SAMPLES -> dataset.columns.filter { it != "uuid" || options.recordIDs } + details
            ExportDataset.WORKOUTS -> dataset.columns + details
            else -> dataset.columns
        }
    }
    private val combinedColumns = union(ExportDataset.entries, "dataset")
    private val measurementColumns =
        union(listOf(ExportDataset.SAMPLES, ExportDataset.AGGREGATES, ExportDataset.WORKOUT_SERIES), "dataset", "type")
    private val workoutColumns = union(listOf(ExportDataset.WORKOUTS, ExportDataset.WORKOUT_ROUTES), "dataset", "type")

    private fun union(datasets: List<ExportDataset>, vararg first: String) =
        (first.toList() + datasets.flatMap(columns::getValue)).distinct()

    override suspend fun records(records: List<HealthRecord>) {
        for (record in records) {
            if (record.type == SyncEngine.WORKOUT) {
                workouts[record.id] = Workout(record)
                continue
            }
            val details = details(record)
            if (record.readings.isEmpty()) sample(record, null, details)
            for (reading in record.readings) sample(record, reading, details)
            count(ExportDataset.SAMPLES, maxOf(1, record.readings.size))
        }
    }

    private fun sample(record: HealthRecord, reading: Reading?, details: List<String>) {
        val metric = when {
            reading != null -> vocabulary.metric(record.type, reading.field)
            record.type == SLEEP -> vocabulary.metric(record.type, "stage")
            else -> null
        }
        val state = when (val value = reading?.value) {
            is ReadingValue.State -> value.name
            // A night without stages is one of sleep, as on the server.
            null -> if (record.type == SLEEP) "asleep" else ""
            is ReadingValue.Number -> ""
        }
        val value = when (val value = reading?.value) {
            is ReadingValue.Number -> CsvField.number(metric?.convert(value.value) ?: value.value)
            else -> metric?.states?.get(state)?.toString().orEmpty()
        }
        val type = metric?.key ?: if (reading == null) record.type else "${record.type}.${reading.field}"
        if (options.readableNames) names.getOrPut(type) { metric?.name ?: vocabulary.typeName(record.type) }
        write(
            ExportDataset.SAMPLES, type,
            buildList {
                add(type)
                add(metric?.unit.orEmpty())
                if (options.recordIDs) add(record.id)
                add(clock.moment(reading?.start ?: record.start))
                add(clock.moment(reading?.end ?: record.end))
                add(value)
                add(state)
                add(record.app?.let(appName).orEmpty())
                addAll(details)
            },
        )
    }

    override suspend fun workoutRecords(records: List<HealthRecord>) = Unit

    override suspend fun measurements(measurements: List<WorkoutMeasurement>) {
        for (measured in measurements) {
            val workout = workouts[measured.workoutID] ?: continue
            when (measured.metric.key) {
                "distance" -> workout.distance = measured.total
                "active_energy" -> workout.energy = measured.total
            }
            if (measured.points.isEmpty()) continue
            val type = name(measured.metric)
            workout.metrics += readable(type)
            for ((time, value) in measured.points) {
                write(
                    ExportDataset.WORKOUT_SERIES, type,
                    listOf(measured.workoutID, type, measured.metric.unit.orEmpty(), clock.moment(time), CsvField.number(value)),
                )
            }
            count(ExportDataset.WORKOUT_SERIES, measured.points.size)
        }
    }

    override suspend fun routes(routes: List<WorkoutRoute>) {
        for (route in routes) {
            workouts[route.recordID]?.hasRoute = true
            for (point in route.points) {
                write(
                    ExportDataset.WORKOUT_ROUTES, WORKOUT,
                    listOf(
                        route.recordID, clock.moment(point.time),
                        CsvField.number(point.latitude), CsvField.number(point.longitude), CsvField.number(point.altitude),
                        CsvField.number(point.horizontalAccuracy), CsvField.number(point.verticalAccuracy), "", "",
                    ),
                )
            }
            count(ExportDataset.WORKOUT_ROUTES, route.points.size)
        }
    }

    override suspend fun aggregates(buckets: List<AggregateBucket>) {
        for (bucket in buckets) {
            val type = name(bucket.metric)
            if (options.layout == CsvLayout.DAILY_SUMMARY) {
                summarize(bucket, type)
                continue
            }
            write(
                ExportDataset.AGGREGATES, type,
                listOf(
                    type, bucket.function.wire, "1", bucket.unit.wire, ALL_DEVICES,
                    clock.moment(bucket.start), clock.moment(bucket.end),
                    CsvField.number(bucket.value), bucket.metric.unit.orEmpty(),
                ),
            )
        }
        count(ExportDataset.AGGREGATES, buckets.size)
    }

    private fun summarize(bucket: AggregateBucket, type: String) {
        val unit = bucket.metric.unit.orEmpty()
        val series = "$type|${bucket.function.wire}|1|${bucket.unit.wire}|$ALL_DEVICES|$unit"
        summaryColumns.getOrPut(series) {
            if (options.readableNames) "${readable(type)} ${bucket.function.wire}" + (if (unit.isEmpty()) "" else " ($unit)")
            else series
        }
        summary.getOrPut(bucket.start to bucket.end, ::HashMap)[series] = CsvField.number(bucket.value)
        if (++summaryValues > MAX_SUMMARY) throw ExportException.SummaryTooLarge()
    }

    override fun finish(): List<ExportedFile> {
        for ((id, workout) in workouts) {
            val record = workout.record
            write(
                ExportDataset.WORKOUTS, WORKOUT,
                listOf(
                    id, (record.detail?.get("exerciseType") as? JsonPrimitive)?.content.orEmpty(),
                    clock.moment(record.start), clock.moment(record.end),
                    CsvField.number((record.end - record.start) / 1_000.0),
                    CsvField.number(workout.distance), CsvField.number(workout.energy),
                    workout.hasRoute.toString(), workout.metrics.joinToString(","),
                ) + details(record),
            )
        }
        count(ExportDataset.WORKOUTS, workouts.size)
        workouts.clear()
        if (summary.isNotEmpty()) {
            val header = listOf("date", "timeZone", "bucketStart", "bucketEnd") + summaryColumns.values
            val table = table("daily-summary", ExportDataset.AGGREGATES, header)
            for ((bucket, values) in summary) {
                bytes += table.append(
                    listOf(clock.day(bucket.first), query.zone.id, clock.moment(bucket.first), clock.moment(bucket.second)) +
                        summaryColumns.keys.map { values[it].orEmpty() },
                )
            }
            summary.clear()
        }
        return tables.entries.sortedWith(compareBy({ it.value.dataset?.ordinal ?: -1 }, { it.key })).flatMap { it.value.finish() }
    }

    private fun write(dataset: ExportDataset, type: String, cells: List<String>) {
        val columns = columns.getValue(dataset)
        val typeColumn = columns.indexOf("type")
        val shown = if (typeColumn < 0 || !options.readableNames) cells
        else cells.toMutableList().also { it[typeColumn] = readable(type) }
        val table = when (options.layout) {
            CsvLayout.DATASETS, CsvLayout.DAILY_SUMMARY -> {
                bytes += table(dataset.wire, dataset, columns).append(shown)
                return
            }
            CsvLayout.COMBINED -> table("records", null, combinedColumns)
            CsvLayout.DATA_TYPES -> {
                val group = if (type == WORKOUT) workoutColumns else measurementColumns
                table("type-" + type.replace(Regex("[^A-Za-z0-9_]"), "_"), null, group, type)
            }
        }
        val byColumn = columns.zip(shown).toMap()
        val all = if (options.layout == CsvLayout.COMBINED) combinedColumns else if (type == WORKOUT) workoutColumns else measurementColumns
        bytes += table.append(
            all.map {
                when (it) {
                    "dataset" -> dataset.wire
                    "type" -> byColumn[it] ?: readable(type)
                    else -> byColumn[it].orEmpty()
                }
            },
        )
    }

    private fun table(key: String, dataset: ExportDataset?, columns: List<String>, type: String? = null) =
        tables.getOrPut(key) { CsvTable(files.directory, "$name-$key", dataset, columns, options.rowsPerFile, type) }

    /** The key, whose name [readable] then knows. */
    private fun name(metric: ExportMetric): String = metric.key.also { names.getOrPut(it, metric::name) }

    private fun readable(type: String): String = when {
        !options.readableNames -> type
        type == WORKOUT -> vocabulary.typeName(SyncEngine.WORKOUT)
        else -> names[type] ?: type
    }

    private fun details(record: HealthRecord): List<String> = buildList {
        if (options.sourceDetails) {
            add(record.app.orEmpty())
            add(listOfNotNull(record.device?.manufacturer, record.device?.model).joinToString(" "))
            add(record.device?.type.orEmpty())
            add(record.method.wire)
        }
        if (options.metadata) {
            val rest = buildJsonObject {
                record.startOffset?.let { put("startOffset", it) }
                record.endOffset?.let { put("endOffset", it) }
                record.modified?.let { put("modified", it) }
                record.clientID?.let { put("clientID", it) }
                record.clientVersion?.let { put("clientVersion", it) }
                record.detail?.forEach { (key, value) -> put(key, value) }
            }
            add(rest.toString())
        }
    }

    private companion object {
        const val SLEEP = "SleepSessionRecord"
        const val WORKOUT = "workout"
        const val MAX_SUMMARY = 1_000_000
    }
}

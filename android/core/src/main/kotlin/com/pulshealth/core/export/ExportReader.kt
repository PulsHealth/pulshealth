package com.pulshealth.core.export

import com.pulshealth.core.DailyRule
import com.pulshealth.core.HealthAccess
import com.pulshealth.core.HealthRecord
import com.pulshealth.core.HistoryPage
import com.pulshealth.core.ReadingValue
import com.pulshealth.core.RouteAnswer
import com.pulshealth.core.SourceBusyException
import com.pulshealth.core.SourceRecord
import com.pulshealth.core.SyncEngine
import com.pulshealth.core.WorkoutRoute
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive

/**
 * Health Connect, as an export needs it. A call that could not look throws; it
 * never answers "nothing there". That includes a read while the app is off
 * screen, which Android answers with nothing.
 */
interface ExportSource {
    suspend fun access(): HealthAccess

    /** Records that start in [start, end), oldest first; some that start earlier may be among them. */
    suspend fun page(type: String, start: Long?, end: Long, pageToken: String?, pageSize: Int): HistoryPage

    suspend fun route(recordID: String): RouteAnswer

    /**
     * Android's own sums, which count a walk once when a phone and a watch both
     * recorded it: the value for each bucket that has one, by its start.
     */
    suspend fun sums(type: String, field: String, unit: AggregateUnit, start: Long, end: Long): Map<Long, Double>
}

/**
 * Reads one export from Health Connect and hands it to a destination, files or
 * something else. It knows nothing of what was synced, and changes nothing there.
 */
class ExportReader(
    private val source: ExportSource,
    private val query: ExportQuery,
    private val destination: ExportDestination,
    private val onProgress: (ExportProgress) -> Unit = {},
) {
    private val end = minOf(query.end ?: query.now, query.now)
    private val failures = mutableListOf<ExportIssue>()
    private val warnings = mutableListOf<ExportIssue>()
    private var access = HealthAccess(emptySet(), background = false, history = false)
    private var progress = ExportProgress()
    private val workouts = mutableListOf<Workout>()

    private class Workout(val id: String, val start: Long, val end: Long, val app: String?)

    suspend fun read(): ExportOutcome {
        report(ExportProgress.Phase.PREPARING)
        access = source.access()
        // Without the history permission nothing older than 30 days is there
        // to read, or somewhat older if access was given long ago.
        val limit = if (access.history) null else query.now - THIRTY_DAYS
        readRecords(limit)
        readSums(limit)
        if (workouts.isNotEmpty()) readWorkoutMeasurements()
        return ExportOutcome(failures, warnings, limit?.takeIf { query.start == null || query.start < it })
    }

    // Records

    /** Reads each type once, for its rows and for its averages together. */
    private suspend fun readRecords(limit: Long?) {
        val averages = query.selection.aggregates.filterNot(::isAndroidsOwn).groupBy { it.type }
        // Workouts first: their maps are what the person is asked about.
        val types = (query.selection.types + averages.keys).sortedBy { it != SyncEngine.WORKOUT }
        for (type in types) {
            if (type !in access.types) {
                failures += ExportIssue(ExportIssue.Kind.NO_ACCESS, type)
                continue
            }
            attempt(type) { readRecords(type, type in query.selection.types, averages[type].orEmpty(), limit) }
        }
    }

    private suspend fun readRecords(type: String, wanted: Boolean, averages: List<AggregateSeries>, limit: Long?) {
        val stats = averages.groupBy { it.field to it.unit }.map { (key, series) ->
            val grid = BucketGrid(key.second, query.zone, query.countedFrom)
            val from = firstBucket(grid, limit)
            Stats(series, grid, from, BucketStats(grid, from ?: Long.MIN_VALUE, end))
        }
        val starts = stats.map { it.from } + listOfNotNull(query.start.takeIf { wanted })
        val start = if ((wanted && query.start == null) || starts.any { it == null }) null else starts.filterNotNull().min()
        var missingMaps = 0
        read(type, start, end, if (wanted) ExportProgress.Phase.SAMPLES else ExportProgress.Phase.AGGREGATES) { page ->
            for (stat in stats) {
                val field = field(type, stat.series.first().field) ?: continue
                page.forEach { stat.stats.add(it.record, field.name, field::convert) }
            }
            if (!wanted) return@read
            val chosen = page.filter { query.start == null || it.record.start >= query.start }
            writing { destination.records(chosen.map { it.record }) }
            if (type != SyncEngine.WORKOUT) return@read
            chosen.mapTo(workouts) { Workout(it.record.id, it.record.start, it.record.end, it.record.app) }
            if (query.selection.routes) {
                for (item in chosen) {
                    var answer = item.route
                    if (answer == RouteAnswer.NeedsConsent) answer = patiently(type) { source.route(item.record.id) }
                    when (answer) {
                        is RouteAnswer.Available -> writeRoute(answer.route)
                        RouteAnswer.NeedsConsent -> missingMaps++
                        RouteAnswer.None, RouteAnswer.RecordGone -> Unit
                    }
                }
            }
        }
        if (missingMaps > 0) warnings += ExportIssue(ExportIssue.Kind.MAPS_NOT_ALLOWED, type, missingMaps)
        for (stat in stats) {
            val values = stat.stats.finish()
            for (series in stat.series) {
                writeBuckets(series, stat.grid, stat.from, values.mapValues { (_, value) ->
                    when (series.function) {
                        AggregateFunction.AVERAGE -> value.average
                        AggregateFunction.MIN -> value.min
                        AggregateFunction.MAX -> value.max
                        AggregateFunction.LATEST -> value.latest
                        AggregateFunction.SUM -> value.sum
                    }
                })
            }
        }
    }

    private class Stats(val series: List<AggregateSeries>, val grid: BucketGrid, val from: Long?, val stats: BucketStats)

    private suspend fun writeRoute(route: WorkoutRoute) {
        if (route.points.isNotEmpty()) writing { destination.routes(listOf(route)) }
    }

    /**
     * Every page of a type. A page's size follows how much the last one held,
     * since a record is one weight or a day of heart rates.
     */
    private suspend fun read(
        type: String,
        start: Long?,
        end: Long,
        phase: ExportProgress.Phase,
        use: suspend (List<SourceRecord>) -> Unit,
    ) {
        var token: String? = null
        var size = FIRST_PAGE
        do {
            report(phase, type)
            val page = patiently(type) { source.page(type, start, end, token, size) }
            use(page.records.filter { it.record.start < end })
            val held = page.records.sumOf { maxOf(1, it.record.readings.size) + routePoints(it.route) }
            if (page.records.isNotEmpty()) {
                val each = maxOf(1.0, held.toDouble() / page.records.size)
                size = (READINGS_PER_PAGE / each).toInt().coerceIn(size / 4, size * 4).coerceIn(10, MAX_PAGE)
            }
            token = page.nextPageToken
        } while (token != null)
    }

    private fun routePoints(answer: RouteAnswer) = (answer as? RouteAnswer.Available)?.route?.points?.size ?: 0

    // Aggregates

    /**
     * The bucket the range begins in is computed whole, from before the range,
     * unless that is older than what can be read. Null is "from the first record".
     */
    private fun firstBucket(grid: BucketGrid, limit: Long?): Long? {
        val start = query.start ?: limit ?: return null
        val floor = grid.floor(start)
        val earliest = maxOf(limit ?: Long.MIN_VALUE, if (query.onlyWhole) start else Long.MIN_VALUE)
        return if (floor < earliest) grid.floor(earliest).let { if (it < earliest) grid.next(it) else it } else floor
    }

    /**
     * Health Connect's totals count a walk once when a phone and a watch both
     * recorded it. But in those of all calories it fills every gap, and even
     * days without a record, with what a body at rest burns. So these come from
     * the records, of the app and device with the most, like the server's.
     */
    private fun isAndroidsOwn(series: AggregateSeries) =
        series.function == AggregateFunction.SUM && series.type != ESTIMATED

    private suspend fun readSums(limit: Long?) {
        for ((type, all) in query.selection.aggregates.filter(::isAndroidsOwn).groupBy { it.type }) {
            if (type !in access.types) {
                val issue = ExportIssue(ExportIssue.Kind.NO_ACCESS, type)
                if (issue !in failures) failures += issue
                continue
            }
            attempt(type) {
                // Android answers for one bucket after the other, so an export
                // of everything has to know where the data begins.
                report(ExportProgress.Phase.AGGREGATES, type)
                val first = patiently(type) { source.page(type, null, end, null, 1) }.records.firstOrNull()?.record?.start
                    ?: return@attempt
                for (series in all) {
                    val grid = BucketGrid(series.unit, query.zone, query.countedFrom)
                    val field = field(type, series.field) ?: continue
                    var from = maxOf(firstBucket(grid, limit) ?: grid.floor(first), grid.floor(first))
                    val values = HashMap<Long, Double>()
                    while (true) {
                        val starts = grid.starts(from, end, if (grid.isUneven) 1 else BUCKETS_PER_READ)
                        if (starts.isEmpty()) break
                        val to = grid.next(starts.last())
                        report(ExportProgress.Phase.AGGREGATES, type)
                        patiently(type) { source.sums(type, series.field, series.unit, from, to) }
                            .mapValuesTo(values) { field.convert(it.value) }
                        from = to
                    }
                    writeBuckets(series, grid, null, values)
                }
            }
        }
    }

    /** From the first bucket with a value to the end; the empty ones between are rows too. */
    private suspend fun writeBuckets(series: AggregateSeries, grid: BucketGrid, from: Long?, values: Map<Long, Double>) {
        val metric = field(series.type, series.field)?.metric ?: return
        val first = values.keys.minOrNull() ?: return
        for (starts in grid.starts(maxOf(first, from ?: first), end).chunked(5_000)) {
            currentCoroutineContext().ensureActive()
            val buckets = starts.map { AggregateBucket(metric, series.function, series.unit, it, grid.next(it), values[it]) }
            writing { destination.aggregates(buckets) }
        }
    }

    // Workouts

    /**
     * A workout of Health Connect holds no numbers. They are the readings of
     * its time, by the server's rule (`record_span` in its database): nine
     * tenths of a reading lie inside, and all come from one app, the workout's
     * own when it has any.
     */
    private suspend fun readWorkoutMeasurements() {
        workouts.sortBy { it.start }
        val details = query.selection.workoutDetails
        val types = when {
            details -> TOTALS + STREAMS
            destination.takesWorkoutTotals -> TOTALS
            else -> return
        }
        for (type in types) {
            if (type !in access.types) {
                warnings += ExportIssue(ExportIssue.Kind.WORKOUTS_WITHOUT, type)
                continue
            }
            attempt(type, warnings, ExportIssue.Kind.WORKOUTS_WITHOUT) { readWorkoutMeasurements(type) }
        }
    }

    private suspend fun readWorkoutMeasurements(type: String) {
        val alreadyWritten = type in query.selection.types
        if (alreadyWritten && !destination.takesWorkoutTotals) return
        val seen = HashSet<String>()
        for (window in windows()) {
            val open = ArrayDeque(window)
            val measured = HashMap<String, Measured>()
            read(type, window.minOf(::lead), window.maxOf { it.end } + 1, ExportProgress.Phase.WORKOUTS) { page ->
                val around = mutableListOf<HealthRecord>()
                for ((record) in page) {
                    while (open.isNotEmpty() && open.first().end < record.start) close(open.removeFirst(), type, measured)
                    var touches = false
                    for (workout in open) {
                        if (workout.start > record.end) break
                        if (workout.end < record.start) continue
                        touches = true
                        measured.getOrPut(workout.id, ::Measured).add(record, workout)
                    }
                    if (touches && !alreadyWritten && seen.add(record.id)) around += record
                }
                writing { destination.workoutRecords(around) }
            }
            open.forEach { close(it, type, measured) }
        }
    }

    private suspend fun close(workout: Workout, type: String, measured: HashMap<String, Measured>) {
        val all = measured.remove(workout.id)?.apps ?: return
        for (field in all.values.flatMap { it.keys }.distinct().mapNotNull { field(type, it) }) {
            val sums = field.metric.daily == DailyRule.SUM
            val points = all[workout.app]?.get(field.name) ?: all.values.mapNotNull { it[field.name] }.maxBy { points ->
                if (sums) points.sumOf { it.second } else points.size.toDouble()
            }
            val total = if (sums) field.convert(points.sumOf { it.second }) else null
            val converted = if (sums) emptyList() else points.sortedBy { it.first }.map { it.first to field.convert(it.second) }
            writing { destination.measurements(listOf(WorkoutMeasurement(workout.id, field.metric, total, converted))) }
        }
    }

    /** By app and field, what lies inside one workout. */
    private class Measured {
        val apps = LinkedHashMap<String?, HashMap<String, MutableList<Pair<Long, Double>>>>()

        fun add(record: HealthRecord, workout: Workout) {
            for (reading in record.readings) {
                val value = (reading.value as? ReadingValue.Number)?.value ?: continue
                if (reading.start > workout.end || reading.end < workout.start) continue
                val inside = minOf(reading.end, workout.end) - maxOf(reading.start, workout.start)
                if (inside < (reading.end - reading.start) * 0.9) continue
                apps.getOrPut(record.app, ::HashMap).getOrPut(reading.field, ::mutableListOf) += reading.start to value
            }
        }
    }

    /**
     * Android limits how often an app may read, and a person can have thousands
     * of workouts. The ones closest together are read in one go, with what lies
     * between them, until few enough reads are left.
     */
    private fun windows(): List<List<Workout>> {
        val gaps = (1 until workouts.size).map { it to lead(workouts[it]) - workouts[it - 1].end }
        val cuts = gaps.filter { it.second > 0 }.sortedByDescending { it.second }.take(MAX_WINDOWS - 1).map { it.first }.sorted()
        return (listOf(0) + cuts + workouts.size).zipWithNext { from, to -> workouts.subList(from, to) }
    }

    /** Records may begin well before what they say about a workout. */
    private fun lead(workout: Workout) = workout.start - maxOf(workout.end - workout.start, SIX_HOURS)

    // Everything

    /** One type can be unreadable on its own; the others are still worth having. */
    private suspend fun attempt(
        type: String,
        issues: MutableList<ExportIssue> = failures,
        kind: ExportIssue.Kind = ExportIssue.Kind.NOT_READ,
        action: suspend () -> Unit,
    ) = try {
        action()
    } catch (e: CancellationException) {
        throw e
    } catch (e: ExportException) {
        throw e
    } catch (e: Exception) {
        issues += ExportIssue(kind, type, detail = e.message ?: e.javaClass.simpleName)
        Unit
    }

    /** Health Connect gives back what an app may read bit by bit, so waiting helps. */
    private suspend fun <T> patiently(type: String, action: suspend () -> T): T {
        var waited = 0L
        var pause = 5_000L
        while (true) {
            currentCoroutineContext().ensureActive()
            try {
                return action()
            } catch (e: SourceBusyException) {
                if (waited >= MAX_WAIT) throw e
                val phase = progress.phase
                report(ExportProgress.Phase.WAITING, type)
                delay(pause)
                waited += pause
                pause = minOf(pause * 2, 60_000)
                report(phase, type)
            }
        }
    }

    private fun report(phase: ExportProgress.Phase, type: String? = null) {
        progress = ExportProgress(phase, type, destination.rowCount, destination.bytes)
        onProgress(progress)
    }

    /** What the destination throws is never a type that could not be read. */
    private suspend fun writing(action: suspend () -> Unit) = try {
        action()
    } catch (e: CancellationException) {
        throw e
    } catch (e: ExportException) {
        throw e
    } catch (e: Exception) {
        throw ExportException.NotWritten(e)
    }

    companion object {
        private const val THIRTY_DAYS = 30L * 86_400_000
        private const val SIX_HOURS = 6L * 3_600_000
        private const val MAX_WAIT = 20L * 60_000
        private const val FIRST_PAGE = 200
        private const val MAX_PAGE = 5_000
        private const val READINGS_PER_PAGE = 20_000
        private const val BUCKETS_PER_READ = 500
        private const val MAX_WINDOWS = 150
        private const val ESTIMATED = "TotalCaloriesBurnedRecord"
        private val TOTALS = listOf("DistanceRecord", "ActiveCaloriesBurnedRecord")
        private val STREAMS =
            listOf("HeartRateRecord", "SpeedRecord", "PowerRecord", "StepsCadenceRecord", "CyclingPedalingCadenceRecord")

        /** The types a selection reads, for the permissions to ask for. */
        fun typesToRead(selection: ExportSelection, format: ExportFormat): Set<String> = buildSet {
            addAll(selection.types)
            selection.aggregates.mapTo(this) { it.type }
            if (SyncEngine.WORKOUT in selection.types) {
                if (selection.workoutDetails || format == ExportFormat.CSV) addAll(TOTALS)
                if (selection.workoutDetails) addAll(STREAMS)
            }
        }
    }
}

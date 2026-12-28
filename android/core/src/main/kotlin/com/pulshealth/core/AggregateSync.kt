package com.pulshealth.core

import com.pulshealth.core.export.AggregateBucket
import com.pulshealth.core.export.AggregateFunction
import com.pulshealth.core.export.AggregateSeries
import com.pulshealth.core.export.AggregateUnit
import com.pulshealth.core.export.BucketGrid
import com.pulshealth.core.export.ExportDestination
import com.pulshealth.core.export.ExportException
import com.pulshealth.core.export.ExportQuery
import com.pulshealth.core.export.ExportReader
import com.pulshealth.core.export.ExportSelection
import com.pulshealth.core.export.ExportSource
import java.time.Instant
import java.time.ZonedDateTime
import kotlin.coroutines.cancellation.CancellationException

/** One value the phone worked out, such as an hour's average. A null [value] clears an earlier one. */
data class AggregateValue(val series: AggregateSeries, val start: Long, val end: Long, val value: Double?)

/** How far one series has come for one server. */
data class AggregateProgress(
    /** The first day the person had chosen. */
    val from: Long? = null,
    /** Values are confirmed from [through] back to this time. */
    val readBackTo: Long? = null,
    /** They are confirmed back to the first record that may be read. */
    val complete: Boolean = false,
    val hadHistoryAccess: Boolean = false,
    /** Where the last value ends. */
    val through: Long? = null,
    /** When the latest values were last worked out. */
    val checkedAt: Long? = null,
    /** When all values were last worked out. */
    val allAt: Long? = null,
)

/** Where [AggregateProgress] is kept for one server. Times only, never a value. */
interface AggregateStore {
    suspend fun progress(series: AggregateSeries): AggregateProgress
    suspend fun save(series: Collection<AggregateSeries>, progress: AggregateProgress)
}

class MemoryAggregateStore : AggregateStore {
    private val all = mutableMapOf<AggregateSeries, AggregateProgress>()
    override suspend fun progress(series: AggregateSeries) = all[series] ?: AggregateProgress()
    override suspend fun save(series: Collection<AggregateSeries>, progress: AggregateProgress) {
        series.forEach { all[it] = progress }
    }
}

/**
 * Works out the values the person chose and sends them, by the iPhone's rules
 * (`AggregateSync.swift`): only for hours, days, weeks and months that are over,
 * the last month first. Late readings of a watch and corrections change values
 * that were sent, so the last week is worked out again every time, and all of it
 * every 30 days.
 *
 * The numbers are those of an export, read by the same code.
 */
internal class AggregateRun(
    private val source: ExportSource,
    private val access: HealthAccess,
    private val store: AggregateStore,
    private val from: Long?,
    /** Weeks and months count from the first whole day after [from]. */
    private val counted: Boolean,
    private val now: ZonedDateTime,
    /** Asked by the person, so nothing is skipped for having been checked a moment ago. */
    private val asked: Boolean,
    /** Sends some values, once it has made sure that they are still wanted. */
    private val send: suspend (List<AggregateValue>) -> Unit,
) {
    private val time = now.toInstant().toEpochMilli()
    private val first = if (counted && from != null) {
        Instant.ofEpochMilli(from).atZone(now.zone).toLocalDate().let { if (it.atStartOfDay(now.zone).toInstant().toEpochMilli() < from) it.plusDays(1) else it }
    } else {
        null
    }

    /** Without access to older data this is as far as "nothing" means that nothing is there. */
    private val limit = if (access.history) null else time - MONTH

    /** [together] have the same type and unit and have come equally far, so that the type is read once for all. */
    suspend fun run(together: List<AggregateSeries>) {
        val type = together.first().type
        val unit = together.first().unit
        val grid = BucketGrid(unit, now.zone, first)
        fun wholeFrom(time: Long) = grid.floor(time).let { if (it < time) grid.next(it) else it }

        val end = grid.floor(time)
        val oldest = source.page(type, null, time, null, 1).records.firstOrNull()?.record?.start
        // What lies before the oldest record is left as it is: Android can be set
        // to delete old data by itself, and that must not empty the server unseen.
        val bottom = listOfNotNull(
            grid.floor(minOf(oldest ?: Long.MAX_VALUE, time - MONTH)), from?.let(::wholeFrom), limit?.let(::wholeFrom),
        ).max()

        var progress = store.progress(together.first())
        suspend fun save(new: AggregateProgress) {
            store.save(together, new)
            progress = new
        }
        if (progress.through == null && oldest == null) return

        // More can be read now, or is wanted, than when it was read.
        val earlier = progress.from != null && (from == null || from < progress.from!!)
        progress = progress.copy(
            from = from, hadHistoryAccess = access.history,
            complete = progress.complete && !earlier && !(access.history && !progress.hadHistoryAccess),
        )

        val before = progress.through
        val justChecked = before == end && progress.checkedAt?.let { time - it in 0 until HOUR } == true
        if (asked || !justChecked) {
            val span = if (before == null) maxOf(MONTH, 3 * unit.length) else maxOf(WEEK, 3 * unit.length)
            val start = maxOf(bottom, grid.floor((before ?: end) - span))
            if (start < end) work(together, grid, start, end) { before != null && it < before && it >= (progress.readBackTo ?: end) }
            save(progress.copy(readBackTo = minOf(start, progress.readBackTo ?: end), through = end, checkedAt = time))
            if (progress.complete && progress.allAt.let { it == null || time - it !in 0 until MONTH }) {
                save(progress.copy(readBackTo = start, complete = false))
            }
        }
        while (!progress.complete) {
            val top = progress.readBackTo ?: end
            if (top <= bottom) {
                save(progress.copy(complete = true, allAt = time))
                return
            }
            val start = maxOf(bottom, grid.floor(top - AT_ONCE))
            work(together, grid, start, top) { progress.allAt != null }
            save(progress.copy(readBackTo = start))
        }
    }

    /** Sends the values from [start] to [end], and says that there is none where one was sent before. */
    private suspend fun work(series: List<AggregateSeries>, grid: BucketGrid, start: Long, end: Long, sentBefore: (Long) -> Boolean) {
        val found = Values()
        val query = ExportQuery(ExportSelection(aggregates = series.toSet()), start, end, now.zone, time, countedFrom = first)
        val outcome = try {
            ExportReader(Strict(source), query, found).read()
        } catch (e: ExportException.NotWritten) {
            throw e.cause ?: e
        }
        // A type that could not be read to its end has no empty hours to speak of.
        check(outcome.failures.isEmpty()) { "not read" }
        val lines = series.flatMap { one ->
            val metric = RecordType.named(one.type)?.fields?.find { it.name == one.field }?.metric
            grid.starts(start, end).mapNotNull {
                val value = found.values[Values.Key(metric, one.function, it)]
                if (value != null || sentBefore(it)) AggregateValue(one, it, grid.next(it), value) else null
            }
        }
        if (lines.isNotEmpty()) send(lines)
    }

    /** An export goes on without a type that fails. Here the run has to hear of it, with its reason. */
    private class Strict(private val source: ExportSource) : ExportSource {
        private suspend fun <T> strictly(read: suspend () -> T): T = try {
            read()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            throw ExportException.NotWritten(e)
        }

        override suspend fun access() = strictly { source.access() }
        override suspend fun page(type: String, start: Long?, end: Long, pageToken: String?, pageSize: Int) =
            strictly { source.page(type, start, end, pageToken, pageSize) }
        override suspend fun route(recordID: String) = strictly { source.route(recordID) }
        override suspend fun sums(type: String, field: String, unit: AggregateUnit, start: Long, end: Long) =
            strictly { source.sums(type, field, unit, start, end) }
    }

    private class Values : ExportDestination {
        data class Key(val metric: Metric?, val function: AggregateFunction, val start: Long)

        val values = HashMap<Key, Double>()
        override val rowCount get() = values.size.toLong()
        override val bytes get() = 0L
        override suspend fun aggregates(buckets: List<AggregateBucket>) {
            for (it in buckets) it.value?.let { value -> values[Key(it.metric, it.function, it.start)] = value }
        }
        override suspend fun records(records: List<HealthRecord>) = Unit
        override suspend fun workoutRecords(records: List<HealthRecord>) = Unit
        override suspend fun routes(routes: List<WorkoutRoute>) = Unit
    }

    private companion object {
        const val HOUR = 3_600_000L
        const val WEEK = 7 * 24 * HOUR
        const val MONTH = 30 * 24 * HOUR
        const val AT_ONCE = 3 * MONTH

        val AggregateUnit.length
            get() = when (this) {
                AggregateUnit.HOUR -> HOUR
                AggregateUnit.DAY -> 24 * HOUR
                AggregateUnit.WEEK -> WEEK
                AggregateUnit.MONTH -> 31 * 24 * HOUR
            }
    }
}

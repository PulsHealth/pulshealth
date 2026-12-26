package com.pulshealth.core.export

import com.pulshealth.core.HealthRecord
import com.pulshealth.core.Metric
import com.pulshealth.core.ReadingValue
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.temporal.ChronoUnit
import java.time.temporal.TemporalAdjusters
import java.util.TreeMap

/** One value of an [AggregateSeries]; null when there was nothing in that time. */
data class AggregateBucket(
    val metric: Metric,
    val function: AggregateFunction,
    val unit: AggregateUnit,
    val start: Long,
    val end: Long,
    val value: Double?,
)

/**
 * Hours, days, weeks (from Monday) and months by the phone's calendar, so also
 * across clock changes. With [first], weeks and months count from that day, as
 * whoever asked for a stretch of days expects: a month of it is never cut in two.
 */
class BucketGrid(private val unit: AggregateUnit, private val zone: ZoneId, private val first: LocalDate? = null) {
    /** Months from the 29th on are not all as long as Health Connect takes them to be. */
    val isUneven get() = unit == AggregateUnit.MONTH && first != null && first.dayOfMonth > 28

    /** The start of the [first]-based week or month that [day] is in, moved by [more]. */
    private fun counted(first: LocalDate, day: LocalDate, more: Long = 0): LocalDate {
        if (unit == AggregateUnit.WEEK) return first.plusWeeks(Math.floorDiv(ChronoUnit.DAYS.between(first, day), 7L) + more)
        val months = (day.year - first.year) * 12L + day.monthValue - first.monthValue
        return first.plusMonths((if (first.plusMonths(months) > day) months - 1 else months) + more)
    }

    /** The start of the bucket that [time] is in. */
    fun floor(time: Long): Long {
        val local = Instant.ofEpochMilli(time).atZone(zone)
        val day = local.toLocalDate()
        return when (unit) {
            AggregateUnit.HOUR -> local.truncatedTo(ChronoUnit.HOURS)
            AggregateUnit.DAY -> day.atStartOfDay(zone)
            AggregateUnit.WEEK -> (first?.let { counted(it, day) } ?: day.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))).atStartOfDay(zone)
            AggregateUnit.MONTH -> (first?.let { counted(it, day) } ?: day.withDayOfMonth(1)).atStartOfDay(zone)
        }.millis()
    }

    fun next(start: Long): Long {
        val local = Instant.ofEpochMilli(start).atZone(zone)
        val day = local.toLocalDate()
        return when (unit) {
            AggregateUnit.HOUR -> local.plusHours(1)
            AggregateUnit.DAY -> day.plusDays(1).atStartOfDay(zone)
            AggregateUnit.WEEK -> day.plusWeeks(1).atStartOfDay(zone)
            AggregateUnit.MONTH -> (first?.let { counted(it, day, more = 1) } ?: day.plusMonths(1)).atStartOfDay(zone)
        }.millis()
    }

    /** Whole buckets between two boundaries, at most [count] of them. */
    fun starts(from: Long, to: Long, count: Int = Int.MAX_VALUE): List<Long> =
        generateSequence(from, ::next).takeWhile { next(it) <= to }.take(count).toList()

    private fun ZonedDateTime.millis() = toInstant().toEpochMilli()
}

/**
 * Average, lowest, highest and latest of one measurement per bucket, by the
 * server's rule (`record_days` in its database), so that both show the same
 * number: the app and device with the most readings, and in its average every
 * five minutes count the same, or a workout's dense heart rates would outweigh
 * the rest of the day.
 *
 * Records must come in the order of their start.
 */
internal class BucketStats(private val grid: BucketGrid, private val from: Long, private val to: Long) {
    class Values(val sum: Double, val average: Double, val min: Double, val max: Double, val latest: Double)

    private class Stream {
        var count = 0
        var sum = 0.0
        var min = Double.MAX_VALUE
        var max = -Double.MAX_VALUE
        val slots = HashMap<Long, DoubleArray>()

        fun add(time: Long, value: Double) {
            count++
            sum += value
            min = minOf(min, value)
            max = maxOf(max, value)
            val slot = slots.getOrPut(Math.floorDiv(time, SLOT)) { DoubleArray(2) }
            slot[0] += value
            slot[1] += 1.0
        }
    }

    private class Open(val end: Long) {
        // In the order they came, so that a tie always goes the same way.
        val streams = LinkedHashMap<String, Stream>()
        var latest = 0.0
        var latestAt = Long.MIN_VALUE
    }

    private val open = TreeMap<Long, Open>()
    private val closed = TreeMap<Long, Values>()

    fun add(record: HealthRecord, field: String, scale: (Double) -> Double) {
        // No reading begins before its record, so nothing more can come for these.
        while (open.isNotEmpty() && open.firstEntry().value.end <= record.start) close()
        val stream = "${record.app}|${record.device?.type}|${record.device?.manufacturer}|${record.device?.model}"
        for (reading in record.readings) {
            if (reading.field != field || reading.start < from || reading.start >= to) continue
            val number = (reading.value as? ReadingValue.Number)?.value?.let(scale) ?: continue
            val last = open.floorEntry(reading.start)?.takeIf { reading.start < it.value.end }?.value
            val bucket = last ?: grid.floor(reading.start).let { start -> open.getOrPut(start) { Open(grid.next(start)) } }
            if (bucket.end > to) continue
            bucket.streams.getOrPut(stream, ::Stream).add(reading.start, number)
            if (reading.start >= bucket.latestAt) {
                bucket.latestAt = reading.start
                bucket.latest = number
            }
        }
    }

    fun finish(): Map<Long, Values> {
        while (open.isNotEmpty()) close()
        return closed
    }

    private fun close() {
        val (start, bucket) = open.pollFirstEntry()!!
        val stream = bucket.streams.values.maxByOrNull { it.count } ?: return
        closed[start] = Values(
            sum = bucket.streams.values.maxOf { it.sum },
            average = stream.slots.values.sumOf { it[0] / it[1] } / stream.slots.size,
            min = stream.min, max = stream.max, latest = bucket.latest,
        )
    }

    private companion object {
        const val SLOT = 300_000L
    }
}

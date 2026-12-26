package com.pulshealth.app.explore

import com.pulshealth.sync.Bucket
import com.pulshealth.sync.HealthReading
import com.pulshealth.sync.SleepNight
import com.pulshealth.sync.SleepStage
import com.pulshealth.sync.Workout
import java.time.Duration
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.log10
import kotlin.math.pow

/** Lowest, middle and highest, and how many readings lie in each step between them. */
data class ValueRange(
    val lowest: Double,
    val median: Double,
    val highest: Double,
    val from: Double,
    val step: Double,
    val counts: List<Int>,
    /** Readings the bars leave out: rare ones that would squash the rest into a corner. */
    val outside: Int,
    val total: Int,
) {
    companion object {
        fun of(values: List<Double>): ValueRange? {
            if (values.isEmpty()) return null
            val sorted = values.sorted()
            fun at(share: Double) = sorted[((sorted.size - 1) * share).toInt()]
            val low = if (sorted.size >= 200) at(0.005) else sorted.first()
            val high = if (sorted.size >= 200) at(0.995) else sorted.last()
            // Whole numbers in finer steps would leave gaps that mean nothing.
            val whole = sorted.all { it == floor(it) }
            val step = niceStep((high - low) / 20).let { if (whole) maxOf(ceil(it), 1.0) else it }
            val from = floor(low / step) * step
            val counts = IntArray(((high - from) / step + 1e-9).toInt() + 1)
            var outside = 0
            for (value in sorted) {
                val place = floor((value - from) / step + 1e-9).toInt()
                if (place in counts.indices) counts[place]++ else outside++
            }
            return ValueRange(sorted.first(), at(0.5), sorted.last(), from, step, counts.toList(), outside, sorted.size)
        }
    }
}

/** One average for every five minutes with readings, so that dense stretches don't outweigh the day. */
fun evenly(readings: List<HealthReading>): List<Double> =
    readings.filter { it.number != null }.groupBy { it.start.epochSecond / 300 }.values
        .map { own -> own.sumOf { it.number!! } / own.size }

/** The next 1, 2 or 5 times a power of ten. */
fun niceStep(least: Double): Double {
    if (least <= 0 || !least.isFinite()) return 1.0
    val power = 10.0.pow(floor(log10(least)))
    return listOf(1.0, 2.0, 5.0, 10.0).first { it * power >= least * (1 - 1e-9) } * power
}

/** Round numbers from [low] to at least [high], for a chart's side. */
fun niceTicks(low: Double, high: Double, about: Int = 4): List<Double> {
    val step = niceStep((high - low) / about)
    val first = floor(low / step + 1e-9)
    val last = ceil(high / step - 1e-9)
    return List((last - first).toInt() + 1) { (first + it) * step }
}

/** How often a type is recorded, and by which apps. */
data class Recording(
    val perDay: Double,
    val usualGap: Duration?,
    val longestGap: Duration?,
    /** Readings per app, the most first. */
    val apps: List<Pair<String?, Int>>,
    val total: Int,
) {
    companion object {
        fun of(readings: List<HealthReading>, zone: ZoneId = ZoneId.systemDefault()): Recording? {
            if (readings.isEmpty()) return null
            val times = readings.map { it.start }.sorted()
            val gaps = times.zipWithNext { a, b -> Duration.between(a, b) }.sorted()
            val days = times.distinctBy { it.atZone(zone).toLocalDate() }.size
            return Recording(
                perDay = readings.size.toDouble() / days,
                usualGap = gaps.getOrNull(gaps.size / 2),
                longestGap = gaps.lastOrNull(),
                apps = readings.groupingBy { it.app }.eachCount().toList().sortedByDescending { it.second },
                total = readings.size,
            )
        }
    }
}

/** A bar of the sleep chart: one night, or a week's average night. */
data class SleepBar(val start: LocalDateTime, val end: LocalDateTime, val stages: Map<SleepStage, Duration>) {
    val asleep: Duration = stages.filterKeys { it != SleepStage.AWAKE }.values.fold(Duration.ZERO, Duration::plus)
}

/** The longest sleep that ended on each day; the rest are naps, or the same night from another app. */
fun mainNights(nights: List<SleepNight>, from: LocalDate): List<SleepNight> =
    nights.filter { it.day >= from }.groupBy { it.day }.values
        .map { own -> own.maxWith(compareBy({ it.asleep }, { it.stages.size })) }
        .sortedBy { it.day }

fun averageStages(nights: List<SleepNight>): Map<SleepStage, Duration> =
    if (nights.isEmpty()) emptyMap()
    else SleepStage.entries.associateWith { stage ->
        nights.fold(Duration.ZERO) { sum, night -> sum + (night.stages[stage] ?: Duration.ZERO) }
            .dividedBy(nights.size.toLong())
    }.filterValues { !it.isZero }

fun sleepBars(nights: List<SleepNight>, slots: List<Bucket>): List<SleepBar> = slots.map { slot ->
    val own = nights.filter { it.day >= slot.start.toLocalDate() && it.day < slot.end.toLocalDate() }
    SleepBar(slot.start, slot.end, averageStages(own))
}

data class WorkoutWeek(val start: LocalDateTime, val end: LocalDateTime, val time: Duration, val count: Int)

fun workoutWeeks(workouts: List<Workout>, slots: List<Bucket>, zone: ZoneId = ZoneId.systemDefault()): List<WorkoutWeek> =
    slots.map { slot ->
        val own = workouts.filter { it.start.atZone(zone).toLocalDateTime().let { time -> time >= slot.start && time < slot.end } }
        WorkoutWeek(slot.start, slot.end, own.fold(Duration.ZERO) { sum, one -> sum + one.duration }, own.size)
    }

/** Over every finished week since the first workout, the empty ones too. */
fun weeklyAverage(weeks: List<WorkoutWeek>): Duration? {
    val finished = weeks.dropLast(1).dropWhile { it.count == 0 }
    if (finished.isEmpty()) return null
    return finished.fold(Duration.ZERO) { sum, week -> sum + week.time }.dividedBy(finished.size.toLong())
}

/** Days with a value only: a day without the watch is not a day without steps. */
fun average(buckets: List<Bucket>): Double? = buckets.mapNotNull { it.value }.takeIf { it.isNotEmpty() }?.average()

fun daysBetween(from: LocalDate, to: LocalDate) = ChronoUnit.DAYS.between(from, to)

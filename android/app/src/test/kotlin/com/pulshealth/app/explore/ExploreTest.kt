package com.pulshealth.app.explore

import com.pulshealth.core.RecordType
import com.pulshealth.sync.Bucket
import com.pulshealth.sync.BucketSize
import com.pulshealth.sync.BucketValue
import com.pulshealth.sync.HealthConnectReader
import com.pulshealth.sync.HealthField
import com.pulshealth.sync.HealthReader
import com.pulshealth.sync.HealthReading
import com.pulshealth.sync.SleepNight
import com.pulshealth.sync.SleepStage
import com.pulshealth.sync.Workout
import com.pulshealth.sync.bucketsNewestFirst
import java.lang.reflect.Proxy
import java.time.DayOfWeek
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ExploreTest {
    private val day = LocalDate.of(2026, 3, 4) // a Wednesday

    private fun at(hours: Long) = day.atStartOfDay().toInstant(ZoneOffset.UTC).plus(Duration.ofHours(hours))

    // Google Play: whatever the app asks for, the person can see in it.
    @Test
    fun everyTypeTheAppReadsHasAPage() {
        val shown = exploreTypes.mapTo(HashSet()) { it.type }
        assertEquals(emptyList<String>(), RecordType.entries.map { it.wire }.filter { it !in shown })
    }

    @Test
    fun idsAreUnique() = assertEquals(exploreTypes.size, exploreTypes.distinctBy { it.id }.size)

    @Test
    fun rangeCountsEveryReading() {
        val range = ValueRange.of(listOf(60.0, 61.0, 61.0, 70.0, 95.0))!!
        assertEquals(listOf(60.0, 61.0, 95.0), listOf(range.lowest, range.median, range.highest))
        assertEquals(5, range.counts.sum() + range.outside)
        assertEquals(2.0, range.step, 0.0)
        assertNull(ValueRange.of(emptyList()))
    }

    @Test
    fun rangeKeepsRareReadingsOutOfTheChartButCountsThem() {
        val range = ValueRange.of(List(999) { 60.0 + it % 20 } + 5_000.0)!!
        assertEquals(5_000.0, range.highest, 0.0)
        assertEquals(1, range.outside)
        assertTrue(range.counts.size <= 21)
    }

    @Test
    fun rangeOfOneValue() {
        val range = ValueRange.of(listOf(74.6))!!
        assertEquals(1, range.counts.sum())
    }

    @Test
    fun ticksAreRoundAndCoverTheValues() {
        assertEquals(listOf(0.0, 5_000.0, 10_000.0, 15_000.0), niceTicks(0.0, 12_300.0))
        val ticks = niceTicks(71.2, 74.9)
        assertTrue(ticks.first() <= 71.2 && ticks.last() >= 74.9)
    }

    @Test
    fun weeksAreWholeAndDaysAreNot() {
        val weeks = HealthConnectReader.slots(BucketSize.WEEK, day, day.plusDays(7), DayOfWeek.MONDAY)
        assertEquals(LocalDate.of(2026, 3, 2), weeks.first().start.toLocalDate())
        assertEquals(2, weeks.size)
        assertEquals(8, HealthConnectReader.slots(BucketSize.DAY, day, day.plusDays(7)).size)
        assertEquals(24, HealthConnectReader.slots(BucketSize.HOUR, day, day).size)
        assertEquals(1, HealthConnectReader.slots(BucketSize.MONTH, day, day).first().start.dayOfMonth)
    }

    @Test
    fun aYearArrivesNewestFirstAndEndsComplete() = runBlocking {
        val asked = ArrayList<LocalDate>()
        val reader = object : HealthReader by unused() {
            override suspend fun buckets(
                field: HealthField, value: BucketValue, size: BucketSize, from: LocalDate, through: LocalDate,
            ): List<Bucket> {
                asked += from
                return HealthConnectReader.slots(size, from, through).map { it.copy(value = it.start.dayOfYear.toDouble()) }
            }
        }
        val field = HealthField("HeartRateRecord", "beatsPerMinute")
        for (size in listOf(BucketSize.DAY, BucketSize.WEEK, BucketSize.MONTH)) {
            asked.clear()
            val from = day.minusDays(364)
            val parts = reader.bucketsNewestFirst(field, BucketValue.AVERAGE, size, from, day).toList()
            val whole = HealthConnectReader.slots(size, from, day)
            assertTrue(parts.all { part -> part.map { it.start } == whole.map { it.start } })
            assertTrue(parts.first().last().value != null && parts.first().first().value == null)
            assertEquals(whole.map { it.start.dayOfYear.toDouble() }, parts.last().map { it.value })
            assertEquals(asked.sortedDescending(), asked)
        }
    }

    private fun unused() = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(HealthReader::class.java)) { _, _, _ ->
        error("not expected")
    } as HealthReader

    @Test
    fun recordingLooksAtDaysWithReadings() {
        val readings = listOf(0L, 1L, 2L, 72L).map { HealthReading(at(it), at(it), 1.0, app = if (it < 2) "a" else "b") }
        val recording = Recording.of(readings, ZoneOffset.UTC)!!
        assertEquals(2.0, recording.perDay, 0.0)
        assertEquals(Duration.ofHours(1), recording.usualGap)
        assertEquals(Duration.ofHours(70), recording.longestGap)
        assertEquals(4, recording.apps.sumOf { it.second })
    }

    @Test
    fun aWorkoutsManyReadingsCountAsItsMinutes() {
        val rest = List(12) { HealthReading(at(1).plusSeconds(it * 300L), at(1), 60.0) }
        val run = List(300) { HealthReading(at(2).plusSeconds(it.toLong()), at(2), 150.0) }
        assertEquals(List(12) { 60.0 } + 150.0, evenly(rest + run))
    }

    private fun night(day: LocalDate, vararg stages: Pair<SleepStage, Long>) =
        SleepNight(day, Instant.EPOCH, Instant.EPOCH, stages.associate { it.first to Duration.ofMinutes(it.second) })

    @Test
    fun napsAndSecondCopiesDoNotAddToTheNight() {
        val main = night(day, SleepStage.DEEP to 60, SleepStage.LIGHT to 300, SleepStage.AWAKE to 20)
        val nights = mainNights(listOf(night(day, SleepStage.ASLEEP to 30), main, night(day.minusDays(9))), day.minusDays(1))
        assertEquals(listOf(main), nights)
        assertEquals(Duration.ofMinutes(360), nights.single().asleep)
    }

    @Test
    fun aNightWithoutAStageCountsAsNoneOfIt() {
        val average = averageStages(listOf(night(day, SleepStage.DEEP to 60), night(day, SleepStage.LIGHT to 100)))
        assertEquals(Duration.ofMinutes(30), average[SleepStage.DEEP])
        assertEquals(null, average[SleepStage.REM])
    }

    @Test
    fun theUnfinishedWeekIsNotInTheAverage() {
        val slots = List(4) { day.plusWeeks(it.toLong()).atStartOfDay().let { start -> Bucket(start, start.plusWeeks(1), null) } }
        fun workout(week: Long, minutes: Long) = at(week * 7 * 24 + 1).let {
            Workout("$week", "running", null, it, it.plus(Duration.ofMinutes(minutes)), null)
        }
        val weeks = workoutWeeks(listOf(workout(1, 60), workout(3, 600)), slots, ZoneOffset.UTC)
        assertEquals(listOf(0, 1, 0, 1), weeks.map { it.count })
        assertEquals(Duration.ofMinutes(30), weeklyAverage(weeks))
    }

    @Test
    fun unitsOfTheRegion() {
        val us = Region(miles = true, pounds = true, fahrenheit = true)
        assertEquals(98.6, displayUnit("body_temperature", "degC", us).value(37.0), 1e-9)
        assertEquals(1.8, displayUnit("skin_temperature_delta", "degC", us).value(1.0), 1e-9)
        assertEquals("km", displayUnit("distance", "m", Region()).label)
        assertEquals(1.0, displayUnit("distance", "m", us).value(1_609.344), 1e-9)
        assertEquals("%", displayUnit("body_fat", "percent", us).label)
        assertEquals(99.0, displayUnit("blood_glucose", "mmol/L", us).value(5.5), 0.2)
    }
}

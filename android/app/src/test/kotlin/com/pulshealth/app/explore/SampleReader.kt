package com.pulshealth.app.explore

import com.pulshealth.sync.BloodPressure
import com.pulshealth.sync.Bucket
import com.pulshealth.sync.BucketSize
import com.pulshealth.sync.BucketValue
import com.pulshealth.sync.HealthConnectReader
import com.pulshealth.sync.HealthConnectSource
import com.pulshealth.sync.HealthField
import com.pulshealth.sync.HealthReader
import com.pulshealth.sync.HealthReading
import com.pulshealth.sync.HealthReadings
import com.pulshealth.sync.SleepNight
import com.pulshealth.sync.SleepStage
import com.pulshealth.sync.Workout
import com.pulshealth.sync.averageIn
import java.io.File
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.util.zip.GZIPInputStream
import kotlin.random.Random
import org.json.JSONObject

/**
 * Health Connect with an invented person's data: a file in the format of
 * `docs/protocol/records.md`, moved so that it ends today. It holds four weeks;
 * earlier ones repeat them, each a little different.
 */
class SampleReader(
    file: File,
    private val granted: Set<String> = exploreTypes.mapTo(HashSet()) { it.permission } + HealthConnectSource.HISTORY,
    private val now: Instant = Instant.now(),
) : HealthReader {
    private class Sample(val type: String, val start: Long, val end: Long, val app: String, val readings: List<Reading>, val detail: JSONObject?)
    private class Reading(val field: String, val start: Long, val end: Long, val value: Any)

    private val zone = ZoneId.systemDefault()
    private val records: Map<String, List<Sample>>

    init {
        val lines = GZIPInputStream(file.inputStream()).bufferedReader().readLines().map(::JSONObject)
        val today = now.atZone(zone).toLocalDate().atStartOfDay(zone).toInstant().toEpochMilli()
        val shift = today - lines.first().getJSONObject("sample").getLong("midnight")
        val month = lines.mapNotNull { it.optJSONObject("record") }.map { record ->
            val readings = record.getJSONArray("readings")
            Sample(
                record.getString("type"), record.getLong("start") + shift, record.getLong("end") + shift, record.getString("app"),
                List(readings.length()) { index ->
                    readings.getJSONArray(index).run { Reading(getString(0), getLong(1) + shift, getLong(2) + shift, get(3)) }
                },
                record.optJSONObject("detail"),
            )
        }
        records = month.flatMap(::earlier).filter { it.end <= now.toEpochMilli() }.groupBy { it.type }
            .mapValues { (_, own) -> own.sortedByDescending { it.start } }
    }

    private fun earlier(sample: Sample): List<Sample> {
        if (sample.type == "HeartRateRecord" || sample.type == "SpeedRecord" || sample.type == "PowerRecord") return listOf(sample)
        return (0..12).mapNotNull { times ->
            val back = times * 28L * 86_400_000
            val week = Random(((sample.start - back) / (7 * 86_400_000L)).hashCode() * 7_919)
            val busy = 0.4 + week.nextDouble() * 0.7
            if (times > 0 && sample.type == "ExerciseSessionRecord" && Random(sample.start - back).nextDouble() > busy) return@mapNotNull null
            val drift = if (sample.type == "WeightRecord") 1 + times * 0.004 else 1.0
            val factor = when {
                times == 0 -> 1.0
                sample.type in setOf("StepsRecord", "DistanceRecord", "ActiveCaloriesBurnedRecord") -> busy
                else -> drift
            }
            Sample(
                sample.type, sample.start - back, sample.end - back, sample.app,
                sample.readings.map {
                    Reading(it.field, it.start - back, it.end - back, (it.value as? Number)?.let { n -> n.toDouble() * factor } ?: it.value)
                },
                sample.detail,
            )
        }
    }

    private fun of(type: String, from: Instant = Instant.EPOCH) =
        records[type].orEmpty().filter { it.end > from.toEpochMilli() }

    override suspend fun granted() = granted

    override suspend fun latest(type: String): Map<String, Instant> {
        val newest = HashMap<String, Instant>()
        for (record in of(type).take(200)) {
            if (record.readings.isEmpty()) newest.putIfAbsent("", Instant.ofEpochMilli(record.end))
            for (reading in record.readings) newest.merge(reading.field, Instant.ofEpochMilli(reading.end), ::maxOf)
        }
        return newest
    }

    override suspend fun buckets(
        field: HealthField, value: BucketValue, size: BucketSize, from: LocalDate, through: LocalDate,
    ): List<Bucket> {
        val slots = HealthConnectReader.slots(size, from, through)
        if (field.type == "HeartRateRecord" && value == BucketValue.AVERAGE && size != BucketSize.HOUR) {
            val hours = buckets(field, value, BucketSize.HOUR, slots.first().start.toLocalDate(), through)
            return slots.map { it.copy(value = hours.averageIn(it)) }
        }
        val starts = slots.map { it.start }
        val found = readings(field.type, field.field, slots.first().start.atZone(zone).toInstant()).readings
            .filter { it.start.local() >= starts.first() && it.start.local() < slots.last().end }
            .groupBy { reading -> starts.binarySearch(reading.start.local()).let { if (it >= 0) it else -it - 2 } }
        return slots.mapIndexed { index, slot ->
            val numbers = found[index].orEmpty().mapNotNull { it.number }
            slot.copy(
                value = if (numbers.isEmpty()) null else when (value) {
                    BucketValue.TOTAL -> numbers.sum()
                    BucketValue.AVERAGE -> numbers.average()
                    BucketValue.LOWEST -> numbers.min()
                    BucketValue.HIGHEST -> numbers.max()
                },
            )
        }
    }

    private fun Instant.local(): LocalDateTime = atZone(zone).toLocalDateTime()

    override suspend fun readings(type: String, field: String?, from: Instant) = HealthReadings(
        from,
        of(type, from).flatMap { record ->
            if (field == null) {
                listOf(HealthReading(Instant.ofEpochMilli(record.start), Instant.ofEpochMilli(record.end), app = record.app))
            } else {
                record.readings.filter { it.field == field }.map {
                    HealthReading(
                        Instant.ofEpochMilli(it.start), Instant.ofEpochMilli(it.end),
                        (it.value as? Number)?.toDouble(), it.value as? String, record.app,
                    )
                }
            }
        }.sortedByDescending { it.start },
    )

    override suspend fun nights(from: Instant) = of("SleepSessionRecord", from).map { record ->
        val stages = record.readings.groupBy {
            when (it.value) {
                "deep" -> SleepStage.DEEP
                "light" -> SleepStage.LIGHT
                "rem" -> SleepStage.REM
                "sleeping", "unknown" -> SleepStage.ASLEEP
                else -> SleepStage.AWAKE
            }
        }.mapValues { (_, own) -> Duration.ofMillis(own.sumOf { it.end - it.start }) }
        val end = Instant.ofEpochMilli(record.end)
        SleepNight(end.atZone(zone).toLocalDate(), Instant.ofEpochMilli(record.start), end, stages)
    }

    override suspend fun workouts(from: Instant) = of("ExerciseSessionRecord", from).map {
        Workout(
            it.start.toString(), it.detail!!.getString("exerciseType"), it.detail.optString("title").ifEmpty { null },
            Instant.ofEpochMilli(it.start), Instant.ofEpochMilli(it.end), it.app,
        )
    }

    override suspend fun distance(workout: Workout): Double? {
        if (workout.activity !in setOf("running", "walking", "biking", "hiking")) return null
        val metres = of("DistanceRecord", workout.start).filter { it.start < workout.end.toEpochMilli() }
            .sumOf { (it.readings.single().value as Number).toDouble() }
        return metres.takeIf { it > 0 }
    }

    override suspend fun bloodPressure(from: Instant) = of("BloodPressureRecord", from).map { record ->
        fun number(field: String) = (record.readings.first { it.field == field }.value as Number).toDouble()
        BloodPressure(Instant.ofEpochMilli(record.start), number("systolic"), number("diastolic"))
    }.reversed()
}

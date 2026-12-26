package com.pulshealth.sync

import android.content.Context
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.records.BloodPressureRecord
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.request.AggregateGroupByDurationRequest
import androidx.health.connect.client.request.AggregateGroupByPeriodRequest
import androidx.health.connect.client.request.AggregateRequest
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import com.pulshealth.core.HealthRecord
import com.pulshealth.core.ReadingValue
import com.pulshealth.core.RecordType
import java.time.DayOfWeek
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.Period
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.time.temporal.TemporalAdjusters
import java.time.temporal.WeekFields
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow

/** One field of one Health Connect type, such as `HeartRateRecord`, `beatsPerMinute`. */
data class HealthField(val type: String, val field: String)

enum class BucketValue { TOTAL, AVERAGE, LOWEST, HIGHEST }

enum class BucketSize { HOUR, DAY, WEEK, MONTH }

/** A stretch of the chart; no value when nothing was recorded in it. */
data class Bucket(val start: LocalDateTime, val end: LocalDateTime, val value: Double?)

/** A number in the field's unit, or a state's name; neither for a record that only says "this happened". */
data class HealthReading(
    val start: Instant,
    val end: Instant,
    val number: Double? = null,
    val state: String? = null,
    val app: String? = null,
)

/** The newest readings, back to [since]: later than asked for when there were too many. */
data class HealthReadings(val since: Instant, val readings: List<HealthReading>)

enum class SleepStage { DEEP, LIGHT, REM, ASLEEP, AWAKE }

/** One sleep session, on the day the person woke up, where they were then. */
data class SleepNight(val day: LocalDate, val start: Instant, val end: Instant, val stages: Map<SleepStage, Duration>) {
    val asleep: Duration = stages.filterKeys { it != SleepStage.AWAKE }.values.fold(Duration.ZERO, Duration::plus)
}

data class Workout(
    val id: String,
    /** The name in `docs/protocol/records.md`, such as `running`. */
    val activity: String,
    val title: String?,
    val start: Instant,
    val end: Instant,
    val app: String?,
) {
    val duration: Duration = Duration.between(start, end)
}

data class BloodPressure(val time: Instant, val systolic: Double, val diastolic: Double)

/**
 * What the screens read from Health Connect. Nothing here is stored, and
 * nothing here knows how far a sync has got.
 */
interface HealthReader {
    /** The permissions the person has given, by Android's names. */
    suspend fun granted(): Set<String>

    /** The newest reading of each field of a type; a type without fields has one entry, "". */
    suspend fun latest(type: String): Map<String, Instant>

    /** Every bucket from [from] to the end of [through], the empty ones too. */
    suspend fun buckets(
        field: HealthField,
        value: BucketValue,
        size: BucketSize,
        from: LocalDate,
        through: LocalDate,
    ): List<Bucket>

    /** Newest first. A null field reads the records themselves. */
    suspend fun readings(type: String, field: String?, from: Instant): HealthReadings

    suspend fun nights(from: Instant): List<SleepNight>

    /** Newest first. */
    suspend fun workouts(from: Instant): List<Workout>

    /** In metres. Health Connect keeps it apart from the workout. */
    suspend fun distance(workout: Workout): Double?

    /** Oldest first. */
    suspend fun bloodPressure(from: Instant): List<BloodPressure>
}

class HealthConnectReader(context: Context, private val zone: () -> ZoneId = ZoneId::systemDefault) : HealthReader {
    private val client by lazy { HealthConnectClient.getOrCreate(context.applicationContext) }

    override suspend fun granted(): Set<String> = client.permissionController.getGrantedPermissions()

    override suspend fun latest(type: String): Map<String, Instant> {
        // A meal names only some nutrients, so the newest of each needs more
        // than the newest record. One page is a year or so of meals.
        val several = type == "NutritionRecord" || type == "SkinTemperatureRecord"
        val request = request(type, Instant.EPOCH, pageSize = if (several) PAGE else 1)
        val newest = HashMap<String, Instant>()
        for (record in client.readRecords(request).records) {
            val source = record.toSource().record
            if (source.readings.isEmpty()) newest.keepLater("", source.end)
            for (reading in source.readings) newest.keepLater(reading.field, reading.end)
        }
        return newest
    }

    private fun MutableMap<String, Instant>.keepLater(field: String, time: Long) {
        merge(field, Instant.ofEpochMilli(time), ::maxOf)
    }

    override suspend fun buckets(
        field: HealthField,
        value: BucketValue,
        size: BucketSize,
        from: LocalDate,
        through: LocalDate,
    ): List<Bucket> {
        val slots = slots(size, from, through)
        // In its sum of all calories Health Connect fills every gap, and even
        // days without a record, with what a body at rest burns. Nobody
        // recorded that, so these come from the records, as in an export.
        if (field.type == RecordType.TOTAL_CALORIES_BURNED.wire) {
            // The app with the most is another one on another day.
            if (size == BucketSize.WEEK || size == BucketSize.MONTH) {
                val days = buckets(field, value, BucketSize.DAY, slots.first().start.toLocalDate(), through)
                return slots.map { slot -> slot.copy(value = days.valuesIn(slot).takeIf { it.isNotEmpty() }?.sum()) }
            }
            val totals = RecordedTotals(slots.map { it.start.instant().toEpochMilli() }, slots.last().end.instant().toEpochMilli())
            newestFirst(field.type, slots.first().start.instant(), slots.last().end.instant()) { record ->
                totals.add(record.toSource().record, field.field)
                true
            }
            return slots.mapIndexed { index, slot -> slot.copy(value = totals[index]) }
        }
        // Health Connect weighs every reading the same, and a watch takes
        // hundreds in a workout for each one at rest. Hours count alike instead.
        if (field.type == "HeartRateRecord" && value == BucketValue.AVERAGE && size != BucketSize.HOUR) {
            val hours = heartRateHours(slots.first().start.toLocalDate(), through)
            return slots.map { slot -> slot.copy(value = hours.averageIn(slot)) }
        }
        val metric = AggregateMetrics.find(field, value)
        val found: Map<LocalDateTime, Double> = when {
            metric == null -> averages(field, value, slots)
            size == BucketSize.HOUR -> {
                val range = TimeRangeFilter.between(slots.first().start.instant(), slots.last().end.instant())
                client.aggregateGroupByDuration(
                    AggregateGroupByDurationRequest(setOf(metric.metric), range, Duration.ofHours(1)),
                ).mapNotNull { group ->
                    metric.read(group.result)?.let { group.startTime.atZone(zone()).toLocalDateTime() to it }
                }.toMap()
            }
            else -> {
                val period = when (size) {
                    BucketSize.WEEK -> Period.ofDays(7)
                    BucketSize.MONTH -> Period.ofMonths(1)
                    else -> Period.ofDays(1)
                }
                client.aggregateGroupByPeriod(
                    AggregateGroupByPeriodRequest(
                        setOf(metric.metric), TimeRangeFilter.between(slots.first().start, slots.last().end), period,
                    ),
                ).mapNotNull { group -> metric.read(group.result)?.let { group.startTime to it } }.toMap()
            }
        }
        return slots.map { it.copy(value = found[it.start]) }
    }

    /**
     * The hours of past days, only while the app is open: a year of dense heart
     * rate takes Health Connect a long time. The last week is read each time,
     * because a watch can send its readings late, and so is a day without any.
     */
    private val pastHours = ConcurrentHashMap<Pair<ZoneId, LocalDate>, List<Bucket>>()

    private suspend fun heartRateHours(from: LocalDate, through: LocalDate): List<Bucket> {
        val zone = zone()
        val settled = LocalDate.now(zone).minusDays(7)
        val days = generateSequence(from) { it.plusDays(1) }.takeWhile { it <= through }.toList()
        val missing = days.filterNot { pastHours.containsKey(zone to it) }
        val read = HashMap<LocalDate, List<Bucket>>()
        if (missing.isNotEmpty()) {
            var day = missing.first()
            while (day <= missing.last()) {
                // Health Connect returns at most 5,000 stretches at once.
                val last = minOf(day.plusDays(99), missing.last())
                val hours = buckets(HealthField("HeartRateRecord", "beatsPerMinute"), BucketValue.AVERAGE, BucketSize.HOUR, day, last)
                read += hours.groupBy { it.start.toLocalDate() }
                day = last.plusDays(1)
            }
            for ((date, hours) in read) {
                if (date < settled && hours.any { it.value != null }) pastHours[zone to date] = hours
            }
        }
        return days.flatMap { read[it] ?: pastHours[zone to it].orEmpty() }
    }

    /** For the types Health Connect has no aggregates for. A state counts as the time it lasted, in seconds. */
    private suspend fun averages(field: HealthField, value: BucketValue, slots: List<Bucket>): Map<LocalDateTime, Double> {
        val readings = readings(field.type, field.field, slots.first().start.instant()).readings
        return readings
            .mapNotNull { reading ->
                val number = reading.number ?: Duration.between(reading.start, reading.end).seconds.toDouble()
                    .takeIf { value == BucketValue.TOTAL }
                number?.let { reading.start to it }
            }
            .mapNotNull { (time, number) -> slots.startAround(time.atZone(zone()).toLocalDateTime())?.let { it to number } }
            .groupBy({ it.first }, { it.second })
            .mapValues { (_, numbers) ->
                when (value) {
                    BucketValue.TOTAL -> numbers.sum()
                    BucketValue.AVERAGE -> numbers.average()
                    BucketValue.LOWEST -> numbers.min()
                    BucketValue.HIGHEST -> numbers.max()
                }
            }
    }

    private fun LocalDateTime.instant(): Instant = atZone(zone()).toInstant()

    override suspend fun readings(type: String, field: String?, from: Instant): HealthReadings {
        val readings = ArrayList<HealthReading>()
        val reached = newestFirst(type, from) { record ->
            readings += record.toSource().record.readings(field)
            readings.size < MOST_READINGS
        }
        return HealthReadings(reached ?: from, readings.sortedByDescending { it.start })
    }

    private fun HealthRecord.readings(field: String?): List<HealthReading> =
        if (field == null) {
            listOf(HealthReading(Instant.ofEpochMilli(start), Instant.ofEpochMilli(end), app = app))
        } else {
            readings.filter { it.field == field }.map {
                HealthReading(
                    Instant.ofEpochMilli(it.start),
                    Instant.ofEpochMilli(it.end),
                    number = (it.value as? ReadingValue.Number)?.value,
                    state = (it.value as? ReadingValue.State)?.name,
                    app = app,
                )
            }
        }

    override suspend fun nights(from: Instant): List<SleepNight> = buildList {
        newestFirst("SleepSessionRecord", from) { record ->
            record as SleepSessionRecord
            val stages = HashMap<SleepStage, Duration>()
            for (stage in record.stages) {
                stages.merge(stage.kind(), Duration.between(stage.startTime, stage.endTime), Duration::plus)
            }
            // An app that knows no stages says only when the person slept.
            if (stages.isEmpty()) stages[SleepStage.ASLEEP] = Duration.between(record.startTime, record.endTime)
            val zone = record.endZoneOffset ?: zone().rules.getOffset(record.endTime)
            add(SleepNight(record.endTime.atOffset(zone).toLocalDate(), record.startTime, record.endTime, stages))
        }
    }

    private fun SleepSessionRecord.Stage.kind() = when (stage) {
        SleepSessionRecord.STAGE_TYPE_DEEP -> SleepStage.DEEP
        SleepSessionRecord.STAGE_TYPE_LIGHT -> SleepStage.LIGHT
        SleepSessionRecord.STAGE_TYPE_REM -> SleepStage.REM
        SleepSessionRecord.STAGE_TYPE_AWAKE,
        SleepSessionRecord.STAGE_TYPE_AWAKE_IN_BED,
        SleepSessionRecord.STAGE_TYPE_OUT_OF_BED,
        -> SleepStage.AWAKE
        else -> SleepStage.ASLEEP
    }

    override suspend fun workouts(from: Instant): List<Workout> = buildList {
        newestFirst("ExerciseSessionRecord", from) { record ->
            record as ExerciseSessionRecord
            add(
                Workout(
                    record.metadata.id, Names.workout(record.exerciseType), record.title?.takeIf { it.isNotBlank() },
                    record.startTime, record.endTime, record.metadata.dataOrigin.packageName.takeIf { it.isNotEmpty() },
                ),
            )
        }
    }

    override suspend fun distance(workout: Workout): Double? {
        if (!workout.end.isAfter(workout.start)) return null
        val request = AggregateRequest(
            setOf(DistanceRecord.DISTANCE_TOTAL), TimeRangeFilter.between(workout.start, workout.end),
        )
        return client.aggregate(request)[DistanceRecord.DISTANCE_TOTAL]?.inMeters?.takeIf { it > 0 }
    }

    override suspend fun bloodPressure(from: Instant): List<BloodPressure> = buildList {
        newestFirst("BloodPressureRecord", from) { record ->
            record as BloodPressureRecord
            add(
                BloodPressure(
                    record.time, record.systolic.inMillimetersOfMercury, record.diastolic.inMillimetersOfMercury,
                ),
            )
        }
        reverse()
    }

    /** Stops when [visit] says so, and then returns how far back it got. */
    private suspend fun newestFirst(
        type: String,
        from: Instant,
        until: Instant = ahead(type),
        visit: (Record) -> Boolean,
    ): Instant? {
        var page: String? = null
        do {
            val response = client.readRecords(request(type, from, PAGE, page, until))
            for (record in response.records) if (!visit(record)) return Instant.ofEpochMilli(record.toSource().record.start)
            page = response.pageToken
        } while (!page.isNullOrEmpty())
        return null
    }

    // The end is a little ahead, because another device's clock may run fast;
    // a planned workout is ahead by nature.
    private fun ahead(type: String): Instant =
        Instant.now().plus(if (type == RecordType.PLANNED_EXERCISE_SESSION.wire) 365 else 1, ChronoUnit.DAYS)

    private fun request(
        type: String,
        from: Instant,
        pageSize: Int,
        page: String? = null,
        until: Instant = ahead(type),
    ) = ReadRecordsRequest(
        recordType = HealthConnectSource.recordClass(type),
        timeRangeFilter = TimeRangeFilter.between(from, until),
        ascendingOrder = false,
        pageSize = pageSize,
        pageToken = page,
    )

    companion object {
        private const val PAGE = 1_000

        /** About half a year at one a minute; enough for any chart, and it fits in memory. */
        private const val MOST_READINGS = 250_000

        /** Weeks and months are whole, so the first may begin before [from]. */
        fun slots(
            size: BucketSize,
            from: LocalDate,
            through: LocalDate,
            firstDayOfWeek: DayOfWeek = firstDay(),
        ): List<Bucket> {
            var start = when (size) {
                BucketSize.WEEK -> from.with(TemporalAdjusters.previousOrSame(firstDayOfWeek))
                BucketSize.MONTH -> from.withDayOfMonth(1)
                else -> from
            }.atStartOfDay()
            val end = through.plusDays(1).atStartOfDay()
            return buildList {
                while (start < end) {
                    val next = when (size) {
                        BucketSize.HOUR -> start.plusHours(1)
                        BucketSize.DAY -> start.plusDays(1)
                        BucketSize.WEEK -> start.plusWeeks(1)
                        BucketSize.MONTH -> start.plusMonths(1)
                    }
                    add(Bucket(start, next, null))
                    start = next
                }
            }
        }

        fun firstDay(): DayOfWeek = WeekFields.of(Locale.getDefault()).firstDayOfWeek
    }
}

/**
 * Sums of what was recorded, by the rule of the server and of an export: a
 * reading belongs to the stretch it begins in, and where a phone and a watch
 * both recorded, only the app and device with the most counts.
 */
internal class RecordedTotals(private val starts: List<Long>, private val end: Long) {
    private val sums = List(starts.size) { HashMap<List<String?>, Double>() }

    fun add(record: HealthRecord, field: String) {
        val source = listOf(record.app, record.device?.type, record.device?.manufacturer, record.device?.model)
        for (reading in record.readings) {
            val number = (reading.value as? ReadingValue.Number)?.value ?: continue
            if (reading.field != field || reading.start < starts.first() || reading.start >= end) continue
            val place = starts.binarySearch(reading.start)
            sums[if (place >= 0) place else -place - 2].merge(source, number, Double::plus)
        }
    }

    operator fun get(index: Int): Double? = sums[index].values.maxOrNull()
}

private fun List<Bucket>.valuesIn(slot: Bucket): List<Double> =
    filter { it.start >= slot.start && it.start < slot.end }.mapNotNull { it.value }

/** The average of the hours of [slot] that have a value. */
fun List<Bucket>.averageIn(slot: Bucket): Double? = valuesIn(slot).takeIf { it.isNotEmpty() }?.average()

/**
 * The same as [HealthReader.buckets], the newest week first and then up to a
 * month at a time, because a year of dense readings takes long. Every list has all the
 * buckets, and those not read yet have no value; the last list is complete.
 */
fun HealthReader.bucketsNewestFirst(
    field: HealthField,
    value: BucketValue,
    size: BucketSize,
    from: LocalDate,
    through: LocalDate,
): Flow<List<Bucket>> = flow {
    val all = HealthConnectReader.slots(size, from, through).toMutableList()
    var end = all.size
    var days = 7L
    while (end > 0) {
        val latest = all[end - 1].end
        var start = end - 1
        while (start > 0 && all[start].start > latest.minusDays(days)) start--
        val last = minOf(latest.toLocalDate().minusDays(1), through)
        val part = buckets(field, value, size, all[start].start.toLocalDate(), last).associateBy { it.start }
        for (index in start until end) all[index] = part[all[index].start] ?: all[index]
        end = start
        days = minOf(days * 2, 28)
        emit(all.toList())
    }
}

/** The start of the slot that holds [time]. Null after the last one, whose later readings belong to another part of the chart. */
internal fun List<Bucket>.startAround(time: LocalDateTime): LocalDateTime? {
    if (time >= last().end) return null
    val place = binarySearchBy(time) { it.start }
    return this[if (place >= 0) place else maxOf(-place - 2, 0)].start
}

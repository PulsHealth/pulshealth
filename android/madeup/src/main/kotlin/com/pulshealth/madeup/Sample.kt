package com.pulshealth.madeup

import androidx.health.connect.client.records.ActiveCaloriesBurnedRecord
import androidx.health.connect.client.records.BasalMetabolicRateRecord
import androidx.health.connect.client.records.BloodPressureRecord
import androidx.health.connect.client.records.BodyFatRecord
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ExerciseLap
import androidx.health.connect.client.records.ExerciseRoute
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.FloorsClimbedRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.HeartRateVariabilityRmssdRecord
import androidx.health.connect.client.records.HydrationRecord
import androidx.health.connect.client.records.MealType
import androidx.health.connect.client.records.NutritionRecord
import androidx.health.connect.client.records.OxygenSaturationRecord
import androidx.health.connect.client.records.PowerRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.RespiratoryRateRecord
import androidx.health.connect.client.records.RestingHeartRateRecord
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.SpeedRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord
import androidx.health.connect.client.records.Vo2MaxRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.records.metadata.Device
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.units.Energy
import androidx.health.connect.client.units.Length
import androidx.health.connect.client.units.Mass
import androidx.health.connect.client.units.Percentage
import androidx.health.connect.client.units.Power
import androidx.health.connect.client.units.Pressure
import androidx.health.connect.client.units.Velocity
import androidx.health.connect.client.units.Volume
import java.time.Instant
import java.time.ZoneId
import org.json.JSONArray
import org.json.JSONObject

/**
 * Weeks of one invented person, from the file that
 * `scripts/demo-data/records.py --out` writes, moved so that they end now.
 */
class Sample(lines: List<String>, private val now: Instant = Instant.now(), private val zone: ZoneId = ZoneId.systemDefault()) {
    private val items = lines.filter { it.isNotBlank() }.map(::JSONObject)

    /** What was added to every time in the file, in milliseconds. */
    val shift: Long = now.atZone(zone).toLocalDate().atStartOfDay(zone).toInstant().toEpochMilli() -
        items.first().getJSONObject("sample").getLong("midnight")

    private val routes = items.mapNotNull { it.optJSONObject("route") }.associateBy { it.getString("id") }

    /** Those that have ended. */
    fun records(): List<Record> = items.mapNotNull { it.optJSONObject("record") }
        .filter { !time(it.getLong("end")).isAfter(now) }.map(::record)

    private fun time(inFile: Long): Instant = Instant.ofEpochMilli(inFile + shift)

    private class Value(val field: String, val start: Instant, val end: Instant, private val value: Any) {
        val number get() = (value as Number).toDouble()
        val state get() = value as String
    }

    private fun record(json: JSONObject): Record {
        val start = time(json.getLong("start"))
        val end = time(json.getLong("end"))
        val from = zone.rules.getOffset(start)
        val to = zone.rules.getOffset(end)
        val values = json.optJSONArray("readings").orEmpty<JSONArray>()
            .map { Value(it.getString(0), time(it.getLong(1)), time(it.getLong(2)), it.get(3)) }
        val detail = json.optJSONObject("detail") ?: JSONObject()
        val metadata = metadata(json)
        fun one(field: String) = values.first { it.field == field }.number
        return when (val type = json.getString("type")) {
            "StepsRecord" -> StepsRecord(start, from, end, to, one("count").toLong(), metadata)
            "DistanceRecord" -> DistanceRecord(start, from, end, to, Length.meters(one("distance")), metadata)
            "FloorsClimbedRecord" -> FloorsClimbedRecord(start, from, end, to, one("floors"), metadata)
            "ActiveCaloriesBurnedRecord" ->
                ActiveCaloriesBurnedRecord(start, from, end, to, Energy.kilocalories(one("energy")), metadata)
            "TotalCaloriesBurnedRecord" ->
                TotalCaloriesBurnedRecord(start, from, end, to, Energy.kilocalories(one("energy")), metadata)
            "HydrationRecord" -> HydrationRecord(start, from, end, to, Volume.milliliters(one("volume")), metadata)
            "HeartRateRecord" -> HeartRateRecord(
                start, from, end, to, values.map { HeartRateRecord.Sample(it.start, it.number.toLong()) }, metadata,
            )
            "SpeedRecord" -> SpeedRecord(
                start, from, end, to, values.map { SpeedRecord.Sample(it.start, Velocity.metersPerSecond(it.number)) }, metadata,
            )
            "PowerRecord" -> PowerRecord(
                start, from, end, to, values.map { PowerRecord.Sample(it.start, Power.watts(it.number)) }, metadata,
            )
            "RestingHeartRateRecord" -> RestingHeartRateRecord(start, from, one("beatsPerMinute").toLong(), metadata)
            "HeartRateVariabilityRmssdRecord" ->
                HeartRateVariabilityRmssdRecord(start, from, one("heartRateVariabilityMillis"), metadata)
            "OxygenSaturationRecord" -> OxygenSaturationRecord(start, from, Percentage(one("percentage")), metadata)
            "RespiratoryRateRecord" -> RespiratoryRateRecord(start, from, one("rate"), metadata)
            "Vo2MaxRecord" -> Vo2MaxRecord(
                start, from, metadata, one("vo2MillilitersPerMinuteKilogram"), Vo2MaxRecord.MEASUREMENT_METHOD_OTHER,
            )
            "WeightRecord" -> WeightRecord(start, from, Mass.kilograms(one("weight")), metadata)
            "BodyFatRecord" -> BodyFatRecord(start, from, Percentage(one("percentage")), metadata)
            "BasalMetabolicRateRecord" ->
                BasalMetabolicRateRecord(start, from, Power.kilocaloriesPerDay(one("basalMetabolicRate")), metadata)
            "BloodPressureRecord" -> BloodPressureRecord(
                start, from, metadata,
                Pressure.millimetersOfMercury(one("systolic")), Pressure.millimetersOfMercury(one("diastolic")),
                BloodPressureRecord.BODY_POSITION_SITTING_DOWN, BloodPressureRecord.MEASUREMENT_LOCATION_LEFT_UPPER_ARM,
            )
            "SleepSessionRecord" -> SleepSessionRecord(
                start, from, end, to, metadata,
                stages = values.map { SleepSessionRecord.Stage(it.start, it.end, STAGES.getValue(it.state)) },
            )
            "NutritionRecord" -> NutritionRecord(
                start, from, end, to, metadata,
                name = detail.getString("name"),
                mealType = MEALS.getValue(detail.getString("mealType")),
                energy = Energy.kilocalories(one("energy")),
                totalCarbohydrate = Mass.grams(one("totalCarbohydrate")),
                protein = Mass.grams(one("protein")),
                totalFat = Mass.grams(one("totalFat")),
                dietaryFiber = Mass.grams(one("dietaryFiber")),
                sugar = Mass.grams(one("sugar")),
                sodium = Mass.milligrams(one("sodium")),
            )
            "ExerciseSessionRecord" -> ExerciseSessionRecord(
                start, from, end, to, metadata,
                exerciseType = WORKOUTS.getValue(detail.getString("exerciseType")),
                title = detail.getString("title"),
                laps = detail.optJSONArray("laps").orEmpty<JSONObject>().map {
                    ExerciseLap(time(it.getLong("start")), time(it.getLong("end")), Length.meters(it.getDouble("lengthMeters")))
                },
                exerciseRoute = routes[json.getString("id")]?.let { route(it, end) },
            )
            else -> error("the sample has a type this doesn't know: $type")
        }
    }

    /** Health Connect wants every point before the workout's end. */
    private fun route(json: JSONObject, end: Instant) = ExerciseRoute(
        json.getJSONArray("points").orEmpty<JSONArray>().filter { time(it.getLong(0)).isBefore(end) }.map {
            fun meters(at: Int) = if (it.isNull(at)) null else Length.meters(it.getDouble(at))
            ExerciseRoute.Location(
                time(it.getLong(0)), it.getDouble(1), it.getDouble(2),
                altitude = meters(3), horizontalAccuracy = meters(4), verticalAccuracy = meters(5),
            )
        },
    )

    private fun metadata(json: JSONObject): Metadata {
        val from = json.getJSONObject("device")
        val device = Device(
            DEVICES[from.getString("type")] ?: Device.TYPE_UNKNOWN,
            from.optString("manufacturer").ifEmpty { null }, from.optString("model").ifEmpty { null },
        )
        val id = "sample-${json.getString("id")}"
        return when (json.getString("method")) {
            "manual" -> Metadata.manualEntry(id, 1, device)
            "active" -> Metadata.activelyRecorded(device, id, 1)
            else -> Metadata.autoRecorded(device, id, 1)
        }
    }

    private inline fun <reified T> JSONArray?.orEmpty(): List<T> =
        if (this == null) emptyList() else List(length()) { get(it) as T }

    private companion object {
        val DEVICES = mapOf("watch" to Device.TYPE_WATCH, "phone" to Device.TYPE_PHONE, "scale" to Device.TYPE_SCALE)
        val STAGES = mapOf(
            "awake" to SleepSessionRecord.STAGE_TYPE_AWAKE,
            "light" to SleepSessionRecord.STAGE_TYPE_LIGHT,
            "deep" to SleepSessionRecord.STAGE_TYPE_DEEP,
            "rem" to SleepSessionRecord.STAGE_TYPE_REM,
        )
        val MEALS = mapOf(
            "breakfast" to MealType.MEAL_TYPE_BREAKFAST,
            "lunch" to MealType.MEAL_TYPE_LUNCH,
            "dinner" to MealType.MEAL_TYPE_DINNER,
            "snack" to MealType.MEAL_TYPE_SNACK,
        )
        val WORKOUTS = mapOf(
            "running" to ExerciseSessionRecord.EXERCISE_TYPE_RUNNING,
            "biking" to ExerciseSessionRecord.EXERCISE_TYPE_BIKING,
            "walking" to ExerciseSessionRecord.EXERCISE_TYPE_WALKING,
            "hiking" to ExerciseSessionRecord.EXERCISE_TYPE_HIKING,
            "strength_training" to ExerciseSessionRecord.EXERCISE_TYPE_STRENGTH_TRAINING,
        )
    }
}

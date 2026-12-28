package com.pulshealth.sync

import androidx.health.connect.client.records.ActiveCaloriesBurnedRecord
import androidx.health.connect.client.records.ActivityIntensityRecord
import androidx.health.connect.client.records.BasalBodyTemperatureRecord
import androidx.health.connect.client.records.BasalMetabolicRateRecord
import androidx.health.connect.client.records.BloodGlucoseRecord
import androidx.health.connect.client.records.BloodPressureRecord
import androidx.health.connect.client.records.BodyFatRecord
import androidx.health.connect.client.records.BodyTemperatureRecord
import androidx.health.connect.client.records.BodyWaterMassRecord
import androidx.health.connect.client.records.BoneMassRecord
import androidx.health.connect.client.records.CervicalMucusRecord
import androidx.health.connect.client.records.CyclingPedalingCadenceRecord
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ElevationGainedRecord
import androidx.health.connect.client.records.ExerciseCompletionGoal
import androidx.health.connect.client.records.ExercisePerformanceTarget
import androidx.health.connect.client.records.ExerciseRoute
import androidx.health.connect.client.records.ExerciseRouteResult
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.FloorsClimbedRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.HeartRateVariabilityRmssdRecord
import androidx.health.connect.client.records.HeightRecord
import androidx.health.connect.client.records.HydrationRecord
import androidx.health.connect.client.records.IntermenstrualBleedingRecord
import androidx.health.connect.client.records.LeanBodyMassRecord
import androidx.health.connect.client.records.MenstruationFlowRecord
import androidx.health.connect.client.records.MenstruationPeriodRecord
import androidx.health.connect.client.records.MindfulnessSessionRecord
import androidx.health.connect.client.records.NutritionRecord
import androidx.health.connect.client.records.OvulationTestRecord
import androidx.health.connect.client.records.OxygenSaturationRecord
import androidx.health.connect.client.records.PlannedExerciseSessionRecord
import androidx.health.connect.client.records.PowerRecord
import androidx.health.connect.client.records.Record
import androidx.health.connect.client.records.RespiratoryRateRecord
import androidx.health.connect.client.records.RestingHeartRateRecord
import androidx.health.connect.client.records.SexualActivityRecord
import androidx.health.connect.client.records.SkinTemperatureRecord
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.SpeedRecord
import androidx.health.connect.client.records.StepsCadenceRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord
import androidx.health.connect.client.records.Vo2MaxRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.records.WheelchairPushesRecord
import androidx.health.connect.client.records.metadata.Metadata
import com.pulshealth.core.HealthRecord
import com.pulshealth.core.Reading
import com.pulshealth.core.ReadingValue
import com.pulshealth.core.RecordDevice
import com.pulshealth.core.RecordType
import com.pulshealth.core.RecordingMethod
import com.pulshealth.core.RouteAnswer
import com.pulshealth.core.RoutePoint
import com.pulshealth.core.SourceRecord
import com.pulshealth.core.WorkoutRoute
import java.time.Instant
import java.time.ZoneOffset
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/**
 * A record as it is uploaded: docs/protocol/records.md 2.2 says which readings
 * and which details each type has. `EveryTypeTest` compares the two.
 */
internal fun Record.toSource(): SourceRecord = when (this) {
    is StepsRecord -> span(
        RecordType.STEPS, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        whole("count", count.toDouble()),
    )
    is DistanceRecord -> span(
        RecordType.DISTANCE, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        whole("distance", distance.inMeters),
    )
    is ElevationGainedRecord -> span(
        RecordType.ELEVATION_GAINED, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        whole("elevation", elevation.inMeters),
    )
    is FloorsClimbedRecord -> span(
        RecordType.FLOORS_CLIMBED, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        whole("floors", floors),
    )
    is WheelchairPushesRecord -> span(
        RecordType.WHEELCHAIR_PUSHES, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        whole("count", count.toDouble()),
    )
    is ActiveCaloriesBurnedRecord -> span(
        RecordType.ACTIVE_CALORIES_BURNED, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        whole("energy", energy.inKilocalories),
    )
    is TotalCaloriesBurnedRecord -> span(
        RecordType.TOTAL_CALORIES_BURNED, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        whole("energy", energy.inKilocalories),
    )
    is HydrationRecord -> span(
        RecordType.HYDRATION, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        whole("volume", volume.inMilliliters),
    )
    is NutritionRecord -> span(
        RecordType.NUTRITION, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        nutrients(),
        json("name" to name?.let(::text), "mealType" to name(Names.meals, mealType)),
    )

    is StepsCadenceRecord -> span(
        RecordType.STEPS_CADENCE, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        samples.map { at(it.time, "rate", it.rate) },
    )
    is SpeedRecord -> span(
        RecordType.SPEED, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        samples.map { at(it.time, "speed", it.speed.inMetersPerSecond) },
    )
    is PowerRecord -> span(
        RecordType.POWER, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        samples.map { at(it.time, "power", it.power.inWatts) },
    )
    is CyclingPedalingCadenceRecord -> span(
        RecordType.CYCLING_PEDALING_CADENCE, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        samples.map { at(it.time, "revolutionsPerMinute", it.revolutionsPerMinute) },
    )
    is HeartRateRecord -> span(
        RecordType.HEART_RATE, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        samples.map { at(it.time, "beatsPerMinute", it.beatsPerMinute.toDouble()) },
    )
    is SkinTemperatureRecord -> span(
        RecordType.SKIN_TEMPERATURE, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        listOfNotNull(baseline?.let { at(startTime, "baseline", it.inCelsius) }) +
            deltas.map { at(it.time, "delta", it.delta.inCelsius) },
        json("measurementLocation" to name(Names.skinLocations, measurementLocation)),
    )

    is WeightRecord -> moment(RecordType.WEIGHT, metadata, time, zoneOffset, whole("weight", weight.inKilograms))
    is HeightRecord -> moment(RecordType.HEIGHT, metadata, time, zoneOffset, whole("height", height.inMeters))
    is BodyFatRecord -> moment(RecordType.BODY_FAT, metadata, time, zoneOffset, whole("percentage", percentage.value))
    is LeanBodyMassRecord -> moment(
        RecordType.LEAN_BODY_MASS, metadata, time, zoneOffset,
        whole("mass", mass.inKilograms),
    )
    is BoneMassRecord -> moment(RecordType.BONE_MASS, metadata, time, zoneOffset, whole("mass", mass.inKilograms))
    is BodyWaterMassRecord -> moment(
        RecordType.BODY_WATER_MASS, metadata, time, zoneOffset,
        whole("mass", mass.inKilograms),
    )
    is BasalMetabolicRateRecord -> moment(
        RecordType.BASAL_METABOLIC_RATE, metadata, time, zoneOffset,
        whole("basalMetabolicRate", basalMetabolicRate.inKilocaloriesPerDay),
    )
    is Vo2MaxRecord -> moment(
        RecordType.VO2_MAX, metadata, time, zoneOffset,
        whole("vo2MillilitersPerMinuteKilogram", vo2MillilitersPerMinuteKilogram),
        json("measurementMethod" to name(Names.vo2Methods, measurementMethod)),
    )
    is RestingHeartRateRecord -> moment(
        RecordType.RESTING_HEART_RATE, metadata, time, zoneOffset,
        whole("beatsPerMinute", beatsPerMinute.toDouble()),
    )
    is HeartRateVariabilityRmssdRecord -> moment(
        RecordType.HEART_RATE_VARIABILITY_RMSSD, metadata, time, zoneOffset,
        whole("heartRateVariabilityMillis", heartRateVariabilityMillis),
    )
    is OxygenSaturationRecord -> moment(
        RecordType.OXYGEN_SATURATION, metadata, time, zoneOffset,
        whole("percentage", percentage.value),
    )
    is RespiratoryRateRecord -> moment(RecordType.RESPIRATORY_RATE, metadata, time, zoneOffset, whole("rate", rate))
    is BloodPressureRecord -> moment(
        RecordType.BLOOD_PRESSURE, metadata, time, zoneOffset,
        whole("systolic", systolic.inMillimetersOfMercury) + whole("diastolic", diastolic.inMillimetersOfMercury),
        json(
            "bodyPosition" to name(Names.bodyPositions, bodyPosition),
            "measurementLocation" to name(Names.cuffLocations, measurementLocation),
        ),
    )
    is BloodGlucoseRecord -> moment(
        RecordType.BLOOD_GLUCOSE, metadata, time, zoneOffset, whole("level", level.inMillimolesPerLiter),
        json(
            "specimenSource" to name(Names.specimens, specimenSource),
            "mealType" to name(Names.meals, mealType),
            "relationToMeal" to name(Names.relationsToMeal, relationToMeal),
        ),
    )
    is BodyTemperatureRecord -> moment(
        RecordType.BODY_TEMPERATURE, metadata, time, zoneOffset, whole("temperature", temperature.inCelsius),
        json("measurementLocation" to name(Names.temperatureLocations, measurementLocation)),
    )
    is BasalBodyTemperatureRecord -> moment(
        RecordType.BASAL_BODY_TEMPERATURE, metadata, time, zoneOffset, whole("temperature", temperature.inCelsius),
        json("measurementLocation" to name(Names.temperatureLocations, measurementLocation)),
    )

    is SleepSessionRecord -> span(
        RecordType.SLEEP_SESSION, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        stages.map { Part("stage", state(Names.sleepStages, it.stage)!!, it.startTime, it.endTime) },
        titled(title, notes),
    )
    is MindfulnessSessionRecord -> span(
        RecordType.MINDFULNESS_SESSION, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        whole("mindfulnessSessionType", state(Names.mindfulness, mindfulnessSessionType)), titled(title, notes),
    )
    is ActivityIntensityRecord -> span(
        RecordType.ACTIVITY_INTENSITY, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        whole("activityIntensityType", state(Names.intensities, activityIntensityType)),
    )
    is ExerciseSessionRecord -> span(
        RecordType.WORKOUT, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        detail = workoutDetail(), route = routeAnswer(),
    )
    is PlannedExerciseSessionRecord -> span(
        RecordType.PLANNED_EXERCISE_SESSION, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
        detail = planDetail(),
    )

    is MenstruationPeriodRecord -> span(
        RecordType.MENSTRUATION_PERIOD, metadata, startTime, startZoneOffset, endTime, endZoneOffset,
    )
    is MenstruationFlowRecord -> moment(
        RecordType.MENSTRUATION_FLOW, metadata, time, zoneOffset,
        whole("flow", state(Names.flows, flow)),
    )
    is IntermenstrualBleedingRecord -> moment(
        RecordType.INTERMENSTRUAL_BLEEDING, metadata, time, zoneOffset,
        whole("presence", ReadingValue.State("present")),
    )
    is CervicalMucusRecord -> moment(
        RecordType.CERVICAL_MUCUS, metadata, time, zoneOffset,
        whole("appearance", state(Names.mucusAppearances, appearance)),
        json("sensation" to name(Names.mucusSensations, sensation)),
    )
    is OvulationTestRecord -> moment(
        RecordType.OVULATION_TEST, metadata, time, zoneOffset,
        whole("result", state(Names.ovulationResults, result)),
    )
    is SexualActivityRecord -> moment(
        RecordType.SEXUAL_ACTIVITY, metadata, time, zoneOffset,
        whole("protectionUsed", state(Names.protection, protectionUsed)),
    )
    else -> throw IllegalArgumentException("no such type: ${this::class.simpleName}")
}

/** One reading for the record's whole time, which for a moment is that moment. */
private fun whole(field: String, value: ReadingValue?): List<Part> = listOfNotNull(value?.let { Part(field, it) })

private fun whole(field: String, value: Double) = whole(field, ReadingValue.Number(value))

private fun at(time: Instant, field: String, value: Double) = Part(field, ReadingValue.Number(value), time, time)

/**
 * A state's name. The server refuses a whole record over a name it doesn't
 * know, so one that is newer than this app is `unknown`, or left out where the
 * list has no such name.
 */
private fun state(names: Map<Int, String>, value: Int): ReadingValue? =
    (names[value] ?: "unknown".takeIf(names::containsValue))?.let(ReadingValue::State)

private fun name(names: Map<Int, String>, value: Int): JsonElement? = names[value]?.let(::JsonPrimitive)

private fun titled(title: String?, notes: String?) = json("title" to title?.let(::text), "notes" to notes?.let(::text))

/** Only what the meal names: a nutrient left out is not a zero. */
private fun NutritionRecord.nutrients(): List<Part> =
    listOf(
            "energy" to energy?.inKilocalories,
            "energyFromFat" to energyFromFat?.inKilocalories,
            "totalCarbohydrate" to totalCarbohydrate?.inGrams,
            "sugar" to sugar?.inGrams,
            "dietaryFiber" to dietaryFiber?.inGrams,
            "protein" to protein?.inGrams,
            "totalFat" to totalFat?.inGrams,
            "saturatedFat" to saturatedFat?.inGrams,
            "unsaturatedFat" to unsaturatedFat?.inGrams,
            "monounsaturatedFat" to monounsaturatedFat?.inGrams,
            "polyunsaturatedFat" to polyunsaturatedFat?.inGrams,
            "transFat" to transFat?.inGrams,
            "cholesterol" to cholesterol?.inMilligrams,
            "caffeine" to caffeine?.inMilligrams,
            "vitaminA" to vitaminA?.inMicrograms,
            "vitaminB6" to vitaminB6?.inMilligrams,
            "vitaminB12" to vitaminB12?.inMicrograms,
            "vitaminC" to vitaminC?.inMilligrams,
            "vitaminD" to vitaminD?.inMicrograms,
            "vitaminE" to vitaminE?.inMilligrams,
            "vitaminK" to vitaminK?.inMicrograms,
            "biotin" to biotin?.inMicrograms,
            "folate" to folate?.inMicrograms,
            "folicAcid" to folicAcid?.inMicrograms,
            "niacin" to niacin?.inMilligrams,
            "pantothenicAcid" to pantothenicAcid?.inMilligrams,
            "riboflavin" to riboflavin?.inMilligrams,
            "thiamin" to thiamin?.inMilligrams,
            "calcium" to calcium?.inMilligrams,
            "chloride" to chloride?.inMilligrams,
            "chromium" to chromium?.inMicrograms,
            "copper" to copper?.inMicrograms,
            "iodine" to iodine?.inMicrograms,
            "iron" to iron?.inMilligrams,
            "magnesium" to magnesium?.inMilligrams,
            "manganese" to manganese?.inMilligrams,
            "molybdenum" to molybdenum?.inMicrograms,
            "phosphorus" to phosphorus?.inMilligrams,
            "potassium" to potassium?.inMilligrams,
            "selenium" to selenium?.inMicrograms,
            "sodium" to sodium?.inMilligrams,
            "zinc" to zinc?.inMilligrams,
    ).flatMap { (field, amount) -> amount?.let { whole(field, it) }.orEmpty() }

/** A reading before it has its times: without any it is for the record's whole time. */
private class Part(val field: String, val value: ReadingValue, val start: Instant? = null, val end: Instant? = null)

private fun moment(
    type: RecordType,
    metadata: Metadata,
    time: Instant,
    offset: ZoneOffset?,
    readings: List<Part>,
    detail: JsonObject? = null,
) = span(type, metadata, time, offset, time, offset, readings, detail)

private fun span(
    type: RecordType,
    metadata: Metadata,
    start: Instant,
    startOffset: ZoneOffset?,
    end: Instant,
    endOffset: ZoneOffset?,
    readings: List<Part> = emptyList(),
    detail: JsonObject? = null,
    route: RouteAnswer = RouteAnswer.None,
) = SourceRecord(
    HealthRecord(
        id = metadata.id,
        type = type.wire,
        start = start.toEpochMilli(),
        end = end.toEpochMilli(),
        startOffset = startOffset?.totalSeconds,
        endOffset = endOffset?.totalSeconds,
        modified = metadata.lastModifiedTime.toEpochMilli(),
        clientID = metadata.clientRecordId,
        // Zero also when the writing app gave none; without an ID it means nothing.
        clientVersion = metadata.clientRecordId?.let { metadata.clientRecordVersion },
        app = metadata.dataOrigin.packageName.takeIf { it.isNotEmpty() },
        device = metadata.device?.let { RecordDevice(Names.devices[it.type], it.manufacturer, it.model) },
        method = when (metadata.recordingMethod) {
            Metadata.RECORDING_METHOD_ACTIVELY_RECORDED -> RecordingMethod.ACTIVE
            Metadata.RECORDING_METHOD_AUTOMATICALLY_RECORDED -> RecordingMethod.AUTOMATIC
            Metadata.RECORDING_METHOD_MANUAL_ENTRY -> RecordingMethod.MANUAL
            else -> RecordingMethod.UNKNOWN
        },
        readings = readings.map {
            Reading(it.field, (it.start ?: start).toEpochMilli(), (it.end ?: end).toEpochMilli(), it.value)
        },
        detail = detail,
    ),
    route,
)

private fun ExerciseSessionRecord.workoutDetail(): JsonObject = json(
    "exerciseType" to text(Names.workout(exerciseType)),
    "title" to title?.let(::text),
    "notes" to notes?.let(::text),
    "plannedExerciseSessionId" to plannedExerciseSessionId?.let(::text),
    "rateOfPerceivedExertion" to rateOfPerceivedExertion?.let(::JsonPrimitive),
    "segments" to list(segments) {
        json(
            "type" to text(Names.segment(it.segmentType)),
            "start" to JsonPrimitive(it.startTime.toEpochMilli()),
            "end" to JsonPrimitive(it.endTime.toEpochMilli()),
            "repetitions" to it.repetitions.takeIf { count -> count > 0 }?.let(::JsonPrimitive),
            "weightKilograms" to it.weight?.inKilograms?.let(::JsonPrimitive),
            "setIndex" to it.setIndex?.let(::JsonPrimitive),
            "rateOfPerceivedExertion" to it.rateOfPerceivedExertion?.let(::JsonPrimitive),
        )
    },
    "laps" to list(laps) {
        json(
            "start" to JsonPrimitive(it.startTime.toEpochMilli()),
            "end" to JsonPrimitive(it.endTime.toEpochMilli()),
            "lengthMeters" to it.length?.inMeters?.let(::JsonPrimitive),
        )
    },
)

private fun PlannedExerciseSessionRecord.planDetail(): JsonObject = json(
    "exerciseType" to text(Names.workout(exerciseType)),
    "title" to title?.let(::text),
    "notes" to notes?.let(::text),
    "hasExplicitTime" to JsonPrimitive(hasExplicitTime),
    "completedExerciseSessionId" to completedExerciseSessionId?.let(::text),
    "blocks" to list(blocks) { block ->
        json(
            "repetitions" to JsonPrimitive(block.repetitions),
            "description" to block.description?.let(::text),
            "steps" to list(block.steps) { step ->
                json(
                    "type" to text(Names.segment(step.exerciseType)),
                    "phase" to name(Names.phases, step.exercisePhase),
                    "description" to step.description?.let(::text),
                    "goal" to goal(step.completionGoal),
                    "targets" to list(step.performanceTargets, ::target),
                )
            },
        )
    },
)

private fun goal(goal: ExerciseCompletionGoal): JsonObject = when (goal) {
    is ExerciseCompletionGoal.DistanceGoal -> kind("distance", "meters" to goal.distance.inMeters)
    is ExerciseCompletionGoal.DistanceAndDurationGoal ->
        kind("distance_and_duration", "meters" to goal.distance.inMeters, "seconds" to goal.duration.seconds)
    is ExerciseCompletionGoal.StepsGoal -> kind("steps", "steps" to goal.steps)
    is ExerciseCompletionGoal.DurationGoal -> kind("duration", "seconds" to goal.duration.seconds)
    is ExerciseCompletionGoal.RepetitionsGoal -> kind("repetitions", "repetitions" to goal.repetitions)
    is ExerciseCompletionGoal.TotalCaloriesBurnedGoal ->
        kind("total_calories", "kilocalories" to goal.totalCalories.inKilocalories)
    is ExerciseCompletionGoal.ActiveCaloriesBurnedGoal ->
        kind("active_calories", "kilocalories" to goal.activeCalories.inKilocalories)
    ExerciseCompletionGoal.ManualCompletion -> kind("manual")
    else -> kind("unknown")
}

private fun target(target: ExercisePerformanceTarget): JsonObject = when (target) {
    is ExercisePerformanceTarget.PowerTarget ->
        kind("power", "minWatts" to target.minPower.inWatts, "maxWatts" to target.maxPower.inWatts)
    is ExercisePerformanceTarget.SpeedTarget -> kind(
        "speed", "minMetersPerSecond" to target.minSpeed.inMetersPerSecond,
        "maxMetersPerSecond" to target.maxSpeed.inMetersPerSecond,
    )
    is ExercisePerformanceTarget.CadenceTarget ->
        kind("cadence", "minPerMinute" to target.minCadence, "maxPerMinute" to target.maxCadence)
    is ExercisePerformanceTarget.HeartRateTarget ->
        kind("heart_rate", "minPerMinute" to target.minHeartRate, "maxPerMinute" to target.maxHeartRate)
    is ExercisePerformanceTarget.WeightTarget -> kind("weight", "kilograms" to target.mass.inKilograms)
    is ExercisePerformanceTarget.RateOfPerceivedExertionTarget ->
        kind("rate_of_perceived_exertion", "rateOfPerceivedExertion" to target.rpe)
    ExercisePerformanceTarget.AmrapTarget -> kind("as_many_repetitions_as_possible")
    else -> kind("unknown")
}

private fun kind(type: String, vararg numbers: Pair<String, Number>) =
    JsonObject(mapOf("type" to JsonPrimitive(type)) + numbers.associate { (key, value) -> key to JsonPrimitive(value) })

internal fun ExerciseSessionRecord.routeAnswer(): RouteAnswer = when (val result = exerciseRouteResult) {
    is ExerciseRouteResult.Data -> RouteAnswer.Available(result.exerciseRoute.toRoute(metadata.id))
    is ExerciseRouteResult.ConsentRequired -> RouteAnswer.NeedsConsent
    else -> RouteAnswer.None
}

/** The path the person has just allowed in Android's own screen. */
fun ExerciseRoute.toRoute(recordID: String) = WorkoutRoute(
    recordID,
    route.map {
        RoutePoint(
            it.time.toEpochMilli(), it.latitude, it.longitude,
            it.altitude?.inMeters, it.horizontalAccuracy?.inMeters, it.verticalAccuracy?.inMeters,
        )
    },
)

private fun json(vararg entries: Pair<String, JsonElement?>) =
    JsonObject(entries.mapNotNull { (key, value) -> value?.let { key to it } }.toMap())

private fun <T> list(items: List<T>, encode: (T) -> JsonElement) =
    items.takeIf { it.isNotEmpty() }?.let { JsonArray(it.map(encode)) }

/** Databases refuse a zero byte in text, and an app may have written one. */
private fun text(value: String) = JsonPrimitive(value.replace("\u0000", ""))

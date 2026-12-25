package com.pulshealth.madeup

import androidx.health.connect.client.records.ActiveCaloriesBurnedRecord
import androidx.health.connect.client.records.ActivityIntensityRecord
import androidx.health.connect.client.records.BasalBodyTemperatureRecord
import androidx.health.connect.client.records.BasalMetabolicRateRecord
import androidx.health.connect.client.records.BloodGlucoseRecord
import androidx.health.connect.client.records.BloodPressureRecord
import androidx.health.connect.client.records.BodyFatRecord
import androidx.health.connect.client.records.BodyTemperatureMeasurementLocation
import androidx.health.connect.client.records.BodyTemperatureRecord
import androidx.health.connect.client.records.BodyWaterMassRecord
import androidx.health.connect.client.records.BoneMassRecord
import androidx.health.connect.client.records.CervicalMucusRecord
import androidx.health.connect.client.records.CyclingPedalingCadenceRecord
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ElevationGainedRecord
import androidx.health.connect.client.records.ExerciseLap
import androidx.health.connect.client.records.ExerciseRoute
import androidx.health.connect.client.records.ExerciseSegment
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.FloorsClimbedRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.HeartRateVariabilityRmssdRecord
import androidx.health.connect.client.records.HeightRecord
import androidx.health.connect.client.records.HydrationRecord
import androidx.health.connect.client.records.IntermenstrualBleedingRecord
import androidx.health.connect.client.records.LeanBodyMassRecord
import androidx.health.connect.client.records.MealType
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
import androidx.health.connect.client.records.metadata.Device
import androidx.health.connect.client.records.metadata.Metadata
import androidx.health.connect.client.units.BloodGlucose
import androidx.health.connect.client.units.Energy
import androidx.health.connect.client.units.Length
import androidx.health.connect.client.units.Mass
import androidx.health.connect.client.units.Percentage
import androidx.health.connect.client.units.Power
import androidx.health.connect.client.units.Pressure
import androidx.health.connect.client.units.Temperature
import androidx.health.connect.client.units.TemperatureDelta
import androidx.health.connect.client.units.Velocity
import androidx.health.connect.client.units.Volume
import java.time.Instant
import java.time.ZoneOffset

/**
 * One record of every type, with the values of the server's example upload,
 * `docs/protocol/fixtures/records/every-type.ndjson`, in its order. That file is
 * what the app should make of them, so change both or neither.
 *
 * The first record starts at [first] (the file's is [FIRST]) and each later one a
 * minute after the one before.
 */
class EveryType(private val first: Instant = FIRST) {
    private val zone = ZoneOffset.ofHours(1)
    private var minutes = -1L

    /** The next record's start, and its end where it is a span. */
    private fun next(): Instant = first.plusSeconds(60 * ++minutes)
    private val start get() = first.plusSeconds(60 * minutes)
    private val end get() = start.plusSeconds(1_800)
    private fun after(minutes: Long) = start.plusSeconds(60 * minutes)

    private val metadata
        get() = Metadata.autoRecorded(
            Device(Device.TYPE_WATCH, "Example", "Watch 1"), "every-type-${first.epochSecond}-$minutes", 1,
        )

    /** [improved]: this phone's Health Connect knows a set's weight and effort. */
    fun records(improved: Boolean = true): List<Record> {
        minutes = -1
        return activity(improved) + body() + vitals() + sleep() + nutrition() + mindAndCycle() + plan()
    }

    private fun activity(improved: Boolean): List<Record> = listOf<Record>(
        next().let { StepsRecord(it, zone, end, zone, 1_240, metadata) },
        next().let { DistanceRecord(it, zone, end, zone, Length.meters(912.5), metadata) },
        next().let { ElevationGainedRecord(it, zone, end, zone, Length.meters(14.2), metadata) },
        next().let { FloorsClimbedRecord(it, zone, end, zone, 3.5, metadata) },
        next().let { WheelchairPushesRecord(it, zone, end, zone, 210, metadata) },
        next().let { ActiveCaloriesBurnedRecord(it, zone, end, zone, Energy.kilocalories(48.3), metadata) },
        next().let { TotalCaloriesBurnedRecord(it, zone, end, zone, Energy.kilocalories(121.9), metadata) },
        next().let {
            val samples = listOf(StepsCadenceRecord.Sample(it, 112.0), StepsCadenceRecord.Sample(after(1), 118.5))
            StepsCadenceRecord(it, zone, end, zone, samples, metadata)
        },
        next().let {
            val samples = listOf(
                SpeedRecord.Sample(it, Velocity.metersPerSecond(2.7)),
                SpeedRecord.Sample(after(1), Velocity.metersPerSecond(2.9)),
            )
            SpeedRecord(it, zone, end, zone, samples, metadata)
        },
        next().let {
            val samples = listOf(
                PowerRecord.Sample(it, Power.watts(184.0)), PowerRecord.Sample(after(1), Power.watts(201.0)),
            )
            PowerRecord(it, zone, end, zone, samples, metadata)
        },
        next().let {
            val samples = listOf(
                CyclingPedalingCadenceRecord.Sample(it, 82.0), CyclingPedalingCadenceRecord.Sample(after(1), 85.5),
            )
            CyclingPedalingCadenceRecord(it, zone, end, zone, samples, metadata)
        },
        next().let { Vo2MaxRecord(it, zone, metadata, 46.2, Vo2MaxRecord.MEASUREMENT_METHOD_HEART_RATE_RATIO) },
        next().let {
            ActivityIntensityRecord(
                it, zone, end, zone, metadata, ActivityIntensityRecord.ACTIVITY_INTENSITY_TYPE_VIGOROUS,
            )
        },
        next().let {
            ExerciseSessionRecord(
                startTime = it, startZoneOffset = zone, endTime = end, endZoneOffset = zone, metadata = metadata,
                exerciseType = ExerciseSessionRecord.EXERCISE_TYPE_RUNNING, title = "Morning run", notes = "Easy",
                segments = listOf(ExerciseSegment(it, after(10), ExerciseSegment.EXERCISE_SEGMENT_TYPE_RUNNING)),
                laps = listOf(ExerciseLap(it, after(6), Length.kilometers(1.0))),
                exerciseRoute = ExerciseRoute(
                    listOf(
                        ExerciseRoute.Location(
                            it, 45.4642, 9.19, Length.meters(4.0), Length.meters(3.0), Length.meters(120.5),
                        ),
                        ExerciseRoute.Location(after(1), 45.465, 9.191),
                    ),
                ),
                rateOfPerceivedExertion = if (improved) 4f else null,
            )
        },
    )

    private fun body(): List<Record> = listOf<Record>(
        next().let { WeightRecord(it, zone, Mass.kilograms(71.5), metadata) },
        next().let { HeightRecord(it, zone, Length.meters(1.78), metadata) },
        next().let { BodyFatRecord(it, zone, Percentage(18.4), metadata) },
        next().let { LeanBodyMassRecord(it, zone, Mass.kilograms(58.3), metadata) },
        next().let { BoneMassRecord(it, zone, Mass.kilograms(3.1), metadata) },
        next().let { BodyWaterMassRecord(it, zone, Mass.kilograms(42.0), metadata) },
        next().let { BasalMetabolicRateRecord(it, zone, Power.kilocaloriesPerDay(1_650.0), metadata) },
    )

    private fun vitals(): List<Record> = listOf<Record>(
        next().let {
            HeartRateRecord(
                it, zone, end, zone, listOf(HeartRateRecord.Sample(it, 61), HeartRateRecord.Sample(after(1), 63)), metadata,
            )
        },
        next().let { RestingHeartRateRecord(it, zone, 54, metadata) },
        next().let { HeartRateVariabilityRmssdRecord(it, zone, 41.5, metadata) },
        next().let { OxygenSaturationRecord(it, zone, Percentage(97.0), metadata) },
        next().let { RespiratoryRateRecord(it, zone, 14.5, metadata) },
        next().let {
            BloodPressureRecord(
                it, zone, metadata, Pressure.millimetersOfMercury(118.0), Pressure.millimetersOfMercury(76.0),
                BloodPressureRecord.BODY_POSITION_SITTING_DOWN,
                BloodPressureRecord.MEASUREMENT_LOCATION_LEFT_UPPER_ARM,
            )
        },
        next().let {
            BloodGlucoseRecord(
                it, zone, metadata, BloodGlucose.millimolesPerLiter(5.4),
                BloodGlucoseRecord.SPECIMEN_SOURCE_CAPILLARY_BLOOD, MealType.MEAL_TYPE_BREAKFAST,
                BloodGlucoseRecord.RELATION_TO_MEAL_BEFORE_MEAL,
            )
        },
        next().let {
            BodyTemperatureRecord(
                it, zone, metadata, Temperature.celsius(36.7),
                BodyTemperatureMeasurementLocation.MEASUREMENT_LOCATION_EAR,
            )
        },
        next().let {
            BasalBodyTemperatureRecord(
                it, zone, metadata, Temperature.celsius(36.4),
                BodyTemperatureMeasurementLocation.MEASUREMENT_LOCATION_MOUTH,
            )
        },
        next().let {
            val deltas = listOf(
                SkinTemperatureRecord.Delta(after(1), TemperatureDelta.celsius(-0.2)),
                SkinTemperatureRecord.Delta(after(2), TemperatureDelta.celsius(0.3)),
            )
            SkinTemperatureRecord(
                it, zone, end, zone, metadata, deltas, Temperature.celsius(34.1),
                SkinTemperatureRecord.MEASUREMENT_LOCATION_WRIST,
            )
        },
    )

    private fun sleep(): List<Record> = listOf<Record>(
        next().let {
            val stages = List(8) { n ->
                // In the order of Health Connect's numbers, half an hour each.
                SleepSessionRecord.Stage(after(30L * n), after(30L * n + 30), n)
            }
            SleepSessionRecord(it, zone, after(240), zone, metadata, "Night", "Woke up once", stages)
        },
    )

    private fun nutrition(): List<Record> = listOf<Record>(
        next().let { HydrationRecord(it, zone, end, zone, Volume.milliliters(330.0), metadata) },
        next().let {
            NutritionRecord(
                startTime = it, startZoneOffset = zone, endTime = end, endZoneOffset = zone, metadata = metadata,
                name = "Oatmeal with berries", mealType = MealType.MEAL_TYPE_BREAKFAST,
                energy = Energy.kilocalories(1.5),
                energyFromFat = Energy.kilocalories(2.0),
                totalCarbohydrate = Mass.grams(2.5),
                sugar = Mass.grams(3.0),
                dietaryFiber = Mass.grams(3.5),
                protein = Mass.grams(4.0),
                totalFat = Mass.grams(4.5),
                saturatedFat = Mass.grams(5.0),
                unsaturatedFat = Mass.grams(5.5),
                monounsaturatedFat = Mass.grams(6.0),
                polyunsaturatedFat = Mass.grams(6.5),
                transFat = Mass.grams(7.0),
                cholesterol = Mass.milligrams(7.5),
                caffeine = Mass.milligrams(8.0),
                vitaminA = Mass.micrograms(8.5),
                vitaminB6 = Mass.milligrams(9.0),
                vitaminB12 = Mass.micrograms(9.5),
                vitaminC = Mass.milligrams(10.0),
                vitaminD = Mass.micrograms(10.5),
                vitaminE = Mass.milligrams(11.0),
                vitaminK = Mass.micrograms(11.5),
                biotin = Mass.micrograms(12.0),
                folate = Mass.micrograms(12.5),
                folicAcid = Mass.micrograms(13.0),
                niacin = Mass.milligrams(13.5),
                pantothenicAcid = Mass.milligrams(14.0),
                riboflavin = Mass.milligrams(14.5),
                thiamin = Mass.milligrams(15.0),
                calcium = Mass.milligrams(15.5),
                chloride = Mass.milligrams(16.0),
                chromium = Mass.micrograms(16.5),
                copper = Mass.micrograms(17.0),
                iodine = Mass.micrograms(17.5),
                iron = Mass.milligrams(18.0),
                magnesium = Mass.milligrams(18.5),
                manganese = Mass.milligrams(19.0),
                molybdenum = Mass.micrograms(19.5),
                phosphorus = Mass.milligrams(20.0),
                potassium = Mass.milligrams(20.5),
                selenium = Mass.micrograms(21.0),
                sodium = Mass.milligrams(21.5),
                zinc = Mass.milligrams(22.0),
            )
        },
    )

    private fun mindAndCycle(): List<Record> = listOf<Record>(
        next().let {
            MindfulnessSessionRecord(
                it, zone, end, zone, metadata, MindfulnessSessionRecord.MINDFULNESS_SESSION_TYPE_UNGUIDED,
                "Evening", "Ten minutes",
            )
        },
        next().let { MenstruationFlowRecord(it, zone, metadata, MenstruationFlowRecord.FLOW_HEAVY) },
        next().let { IntermenstrualBleedingRecord(it, zone, metadata) },
        next().let {
            CervicalMucusRecord(
                it, zone, metadata, CervicalMucusRecord.APPEARANCE_UNUSUAL, CervicalMucusRecord.SENSATION_LIGHT,
            )
        },
        next().let { OvulationTestRecord(it, zone, OvulationTestRecord.RESULT_NEGATIVE, metadata) },
        next().let { SexualActivityRecord(it, zone, metadata, SexualActivityRecord.PROTECTION_USED_UNPROTECTED) },
        next().let { MenstruationPeriodRecord(it, zone, end, zone, metadata) },
    )

    private fun plan(): List<Record> = listOf<Record>(
        next().let {
            PlannedExerciseSessionRecord(
                startTime = it, startZoneOffset = zone, endTime = end, endZoneOffset = zone, metadata = metadata,
                blocks = emptyList(), exerciseType = ExerciseSessionRecord.EXERCISE_TYPE_RUNNING,
                title = "Intervals", notes = "Track",
            )
        },
    )

    companion object {
        val FIRST: Instant = Instant.ofEpochMilli(1_766_570_400_000)
    }
}

package com.pulshealth.sync

import androidx.health.connect.client.aggregate.AggregateMetric
import androidx.health.connect.client.aggregate.AggregationResult
import androidx.health.connect.client.records.ActiveCaloriesBurnedRecord
import androidx.health.connect.client.records.ActivityIntensityRecord
import androidx.health.connect.client.records.CyclingPedalingCadenceRecord
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ElevationGainedRecord
import androidx.health.connect.client.records.FloorsClimbedRecord
import androidx.health.connect.client.records.HeartRateRecord
import androidx.health.connect.client.records.HeightRecord
import androidx.health.connect.client.records.HydrationRecord
import androidx.health.connect.client.records.MindfulnessSessionRecord
import androidx.health.connect.client.records.NutritionRecord
import androidx.health.connect.client.records.PowerRecord
import androidx.health.connect.client.records.RestingHeartRateRecord
import androidx.health.connect.client.records.SkinTemperatureRecord
import androidx.health.connect.client.records.SpeedRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.StepsCadenceRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord
import androidx.health.connect.client.records.WeightRecord
import androidx.health.connect.client.records.WheelchairPushesRecord
import androidx.health.connect.client.units.Mass
import com.pulshealth.core.RecordType

/**
 * The daily values Health Connect works out itself. For activity and sleep it
 * counts a walk once when the phone and a watch both recorded it, which adding
 * up the records would not. A type that is missing here has none.
 */
internal class AggregateMetrics private constructor(
    val metric: AggregateMetric<*>,
    val read: (AggregationResult) -> Double?,
) {
    companion object {
        fun find(field: HealthField, value: BucketValue): AggregateMetrics? = when (field.type) {
            "NutritionRecord" -> if (value == BucketValue.TOTAL) nutrient(field.field) else null
            else -> table[field]?.get(value)
        }

        private fun <T : Any> of(metric: AggregateMetric<T>, number: (T) -> Double) =
            AggregateMetrics(metric) { result -> result[metric]?.let(number) }

        private fun <T : Any> total(metric: AggregateMetric<T>, number: (T) -> Double) =
            mapOf(BucketValue.TOTAL to of(metric, number))

        private fun <T : Any> levels(
            average: AggregateMetric<T>,
            lowest: AggregateMetric<T>,
            highest: AggregateMetric<T>,
            number: (T) -> Double,
        ) = mapOf(
            BucketValue.AVERAGE to of(average, number),
            BucketValue.LOWEST to of(lowest, number),
            BucketValue.HIGHEST to of(highest, number),
        )

        private val table = mapOf(
            HealthField("StepsRecord", "count") to total(StepsRecord.COUNT_TOTAL, Long::toDouble),
            HealthField("DistanceRecord", "distance") to total(DistanceRecord.DISTANCE_TOTAL) { it.inMeters },
            HealthField("ElevationGainedRecord", "elevation") to
                total(ElevationGainedRecord.ELEVATION_GAINED_TOTAL) { it.inMeters },
            HealthField("FloorsClimbedRecord", "floors") to total(FloorsClimbedRecord.FLOORS_CLIMBED_TOTAL) { it },
            HealthField("WheelchairPushesRecord", "count") to total(WheelchairPushesRecord.COUNT_TOTAL, Long::toDouble),
            HealthField("ActiveCaloriesBurnedRecord", "energy") to
                total(ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL) { it.inKilocalories },
            HealthField("TotalCaloriesBurnedRecord", "energy") to
                total(TotalCaloriesBurnedRecord.ENERGY_TOTAL) { it.inKilocalories },
            HealthField("HydrationRecord", "volume") to total(HydrationRecord.VOLUME_TOTAL) { it.inMilliliters },
            HealthField("MindfulnessSessionRecord", "mindfulnessSessionType") to
                total(MindfulnessSessionRecord.MINDFULNESS_DURATION_TOTAL) { it.seconds.toDouble() },
            HealthField("ActivityIntensityRecord", "activityIntensityType") to
                total(ActivityIntensityRecord.DURATION_TOTAL) { it.seconds.toDouble() },
            HealthField("HeartRateRecord", "beatsPerMinute") to levels(
                HeartRateRecord.BPM_AVG, HeartRateRecord.BPM_MIN, HeartRateRecord.BPM_MAX, Long::toDouble,
            ),
            HealthField("RestingHeartRateRecord", "beatsPerMinute") to levels(
                RestingHeartRateRecord.BPM_AVG, RestingHeartRateRecord.BPM_MIN, RestingHeartRateRecord.BPM_MAX,
                Long::toDouble,
            ),
            HealthField("WeightRecord", "weight") to
                levels(WeightRecord.WEIGHT_AVG, WeightRecord.WEIGHT_MIN, WeightRecord.WEIGHT_MAX) { it.inKilograms },
            HealthField("HeightRecord", "height") to
                levels(HeightRecord.HEIGHT_AVG, HeightRecord.HEIGHT_MIN, HeightRecord.HEIGHT_MAX) { it.inMeters },
            HealthField("SpeedRecord", "speed") to
                levels(SpeedRecord.SPEED_AVG, SpeedRecord.SPEED_MIN, SpeedRecord.SPEED_MAX) { it.inMetersPerSecond },
            HealthField("PowerRecord", "power") to
                levels(PowerRecord.POWER_AVG, PowerRecord.POWER_MIN, PowerRecord.POWER_MAX) { it.inWatts },
            HealthField("StepsCadenceRecord", "rate") to levels(
                StepsCadenceRecord.RATE_AVG, StepsCadenceRecord.RATE_MIN, StepsCadenceRecord.RATE_MAX,
            ) { it },
            HealthField("CyclingPedalingCadenceRecord", "revolutionsPerMinute") to levels(
                CyclingPedalingCadenceRecord.RPM_AVG, CyclingPedalingCadenceRecord.RPM_MIN,
                CyclingPedalingCadenceRecord.RPM_MAX,
            ) { it },
            HealthField("SkinTemperatureRecord", "delta") to levels(
                SkinTemperatureRecord.TEMPERATURE_DELTA_AVG, SkinTemperatureRecord.TEMPERATURE_DELTA_MIN,
                SkinTemperatureRecord.TEMPERATURE_DELTA_MAX,
            ) { it.inCelsius },
        )

        private fun nutrient(field: String): AggregateMetrics? = when (field) {
            "energy" -> of(NutritionRecord.ENERGY_TOTAL) { it.inKilocalories }
            "energyFromFat" -> of(NutritionRecord.ENERGY_FROM_FAT_TOTAL) { it.inKilocalories }
            else -> nutrients[field]?.let { metric -> of(metric) { it.unit(field) } }
        }

        /** In the unit `docs/protocol/metrics.json` gives the nutrient. */
        private fun Mass.unit(field: String): Double =
            when (RecordType.NUTRITION.fields.find { it.name == field }?.unit) {
                "mg" -> inMilligrams
                "mcg" -> inMicrograms
                else -> inGrams
            }

        private val nutrients = mapOf(
            "biotin" to NutritionRecord.BIOTIN_TOTAL,
            "caffeine" to NutritionRecord.CAFFEINE_TOTAL,
            "calcium" to NutritionRecord.CALCIUM_TOTAL,
            "chloride" to NutritionRecord.CHLORIDE_TOTAL,
            "cholesterol" to NutritionRecord.CHOLESTEROL_TOTAL,
            "chromium" to NutritionRecord.CHROMIUM_TOTAL,
            "copper" to NutritionRecord.COPPER_TOTAL,
            "dietaryFiber" to NutritionRecord.DIETARY_FIBER_TOTAL,
            "folate" to NutritionRecord.FOLATE_TOTAL,
            "folicAcid" to NutritionRecord.FOLIC_ACID_TOTAL,
            "iodine" to NutritionRecord.IODINE_TOTAL,
            "iron" to NutritionRecord.IRON_TOTAL,
            "magnesium" to NutritionRecord.MAGNESIUM_TOTAL,
            "manganese" to NutritionRecord.MANGANESE_TOTAL,
            "molybdenum" to NutritionRecord.MOLYBDENUM_TOTAL,
            "monounsaturatedFat" to NutritionRecord.MONOUNSATURATED_FAT_TOTAL,
            "niacin" to NutritionRecord.NIACIN_TOTAL,
            "pantothenicAcid" to NutritionRecord.PANTOTHENIC_ACID_TOTAL,
            "phosphorus" to NutritionRecord.PHOSPHORUS_TOTAL,
            "polyunsaturatedFat" to NutritionRecord.POLYUNSATURATED_FAT_TOTAL,
            "potassium" to NutritionRecord.POTASSIUM_TOTAL,
            "protein" to NutritionRecord.PROTEIN_TOTAL,
            "riboflavin" to NutritionRecord.RIBOFLAVIN_TOTAL,
            "saturatedFat" to NutritionRecord.SATURATED_FAT_TOTAL,
            "selenium" to NutritionRecord.SELENIUM_TOTAL,
            "sodium" to NutritionRecord.SODIUM_TOTAL,
            "sugar" to NutritionRecord.SUGAR_TOTAL,
            "thiamin" to NutritionRecord.THIAMIN_TOTAL,
            "totalCarbohydrate" to NutritionRecord.TOTAL_CARBOHYDRATE_TOTAL,
            "totalFat" to NutritionRecord.TOTAL_FAT_TOTAL,
            "transFat" to NutritionRecord.TRANS_FAT_TOTAL,
            "unsaturatedFat" to NutritionRecord.UNSATURATED_FAT_TOTAL,
            "vitaminA" to NutritionRecord.VITAMIN_A_TOTAL,
            "vitaminB12" to NutritionRecord.VITAMIN_B12_TOTAL,
            "vitaminB6" to NutritionRecord.VITAMIN_B6_TOTAL,
            "vitaminC" to NutritionRecord.VITAMIN_C_TOTAL,
            "vitaminD" to NutritionRecord.VITAMIN_D_TOTAL,
            "vitaminE" to NutritionRecord.VITAMIN_E_TOTAL,
            "vitaminK" to NutritionRecord.VITAMIN_K_TOTAL,
            "zinc" to NutritionRecord.ZINC_TOTAL,
        )
    }
}

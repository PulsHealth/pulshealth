package com.pulshealth.sync

import androidx.health.connect.client.aggregate.AggregateMetric
import androidx.health.connect.client.aggregate.AggregationResult
import androidx.health.connect.client.records.ActiveCaloriesBurnedRecord
import androidx.health.connect.client.records.DistanceRecord
import androidx.health.connect.client.records.ElevationGainedRecord
import androidx.health.connect.client.records.FloorsClimbedRecord
import androidx.health.connect.client.records.HydrationRecord
import androidx.health.connect.client.records.NutritionRecord
import androidx.health.connect.client.records.StepsRecord
import androidx.health.connect.client.records.TotalCaloriesBurnedRecord
import androidx.health.connect.client.records.WheelchairPushesRecord
import androidx.health.connect.client.units.Energy
import androidx.health.connect.client.units.Length
import androidx.health.connect.client.units.Mass
import androidx.health.connect.client.units.Volume

/**
 * Health Connect's own totals, by type and field, in the units the records are
 * read in. They count a walk once when a phone and a watch both recorded it.
 */
internal object ExportSums {
    class Sum<T : Any>(val metric: AggregateMetric<T>, private val inUnit: (T) -> Double) {
        /**
         * Null for a time without records, for which Android can still name a
         * number. Only its sources tell, and without them 0 can be either.
         */
        fun of(result: AggregationResult, namesSources: Boolean): Double? {
            if (namesSources && result.dataOrigins.isEmpty()) return null
            return result[metric]?.let(inUnit)?.takeIf { namesSources || it > 0 }
        }
    }

    operator fun get(type: String, field: String): Sum<*>? = when (type) {
        "StepsRecord" -> Sum(StepsRecord.COUNT_TOTAL, Long::toDouble)
        "DistanceRecord" -> Sum(DistanceRecord.DISTANCE_TOTAL, Length::inMeters)
        "ElevationGainedRecord" -> Sum(ElevationGainedRecord.ELEVATION_GAINED_TOTAL, Length::inMeters)
        "FloorsClimbedRecord" -> Sum(FloorsClimbedRecord.FLOORS_CLIMBED_TOTAL) { it }
        "WheelchairPushesRecord" -> Sum(WheelchairPushesRecord.COUNT_TOTAL, Long::toDouble)
        "ActiveCaloriesBurnedRecord" -> Sum(ActiveCaloriesBurnedRecord.ACTIVE_CALORIES_TOTAL, Energy::inKilocalories)
        "TotalCaloriesBurnedRecord" -> Sum(TotalCaloriesBurnedRecord.ENERGY_TOTAL, Energy::inKilocalories)
        "HydrationRecord" -> Sum(HydrationRecord.VOLUME_TOTAL, Volume::inMilliliters)
        "NutritionRecord" -> nutrition[field]
        else -> null
    }

    private fun grams(metric: AggregateMetric<Mass>) = Sum(metric, Mass::inGrams)
    private fun milligrams(metric: AggregateMetric<Mass>) = Sum(metric, Mass::inMilligrams)
    private fun micrograms(metric: AggregateMetric<Mass>) = Sum(metric, Mass::inMicrograms)

    private val nutrition: Map<String, Sum<*>> = mapOf(
        "energy" to Sum(NutritionRecord.ENERGY_TOTAL, Energy::inKilocalories),
        "energyFromFat" to Sum(NutritionRecord.ENERGY_FROM_FAT_TOTAL, Energy::inKilocalories),
        "totalCarbohydrate" to grams(NutritionRecord.TOTAL_CARBOHYDRATE_TOTAL),
        "sugar" to grams(NutritionRecord.SUGAR_TOTAL),
        "dietaryFiber" to grams(NutritionRecord.DIETARY_FIBER_TOTAL),
        "protein" to grams(NutritionRecord.PROTEIN_TOTAL),
        "totalFat" to grams(NutritionRecord.TOTAL_FAT_TOTAL),
        "saturatedFat" to grams(NutritionRecord.SATURATED_FAT_TOTAL),
        "unsaturatedFat" to grams(NutritionRecord.UNSATURATED_FAT_TOTAL),
        "monounsaturatedFat" to grams(NutritionRecord.MONOUNSATURATED_FAT_TOTAL),
        "polyunsaturatedFat" to grams(NutritionRecord.POLYUNSATURATED_FAT_TOTAL),
        "transFat" to grams(NutritionRecord.TRANS_FAT_TOTAL),
        "cholesterol" to milligrams(NutritionRecord.CHOLESTEROL_TOTAL),
        "caffeine" to milligrams(NutritionRecord.CAFFEINE_TOTAL),
        "vitaminA" to micrograms(NutritionRecord.VITAMIN_A_TOTAL),
        "vitaminB6" to milligrams(NutritionRecord.VITAMIN_B6_TOTAL),
        "vitaminB12" to micrograms(NutritionRecord.VITAMIN_B12_TOTAL),
        "vitaminC" to milligrams(NutritionRecord.VITAMIN_C_TOTAL),
        "vitaminD" to micrograms(NutritionRecord.VITAMIN_D_TOTAL),
        "vitaminE" to milligrams(NutritionRecord.VITAMIN_E_TOTAL),
        "vitaminK" to micrograms(NutritionRecord.VITAMIN_K_TOTAL),
        "biotin" to micrograms(NutritionRecord.BIOTIN_TOTAL),
        "folate" to micrograms(NutritionRecord.FOLATE_TOTAL),
        "folicAcid" to micrograms(NutritionRecord.FOLIC_ACID_TOTAL),
        "niacin" to milligrams(NutritionRecord.NIACIN_TOTAL),
        "pantothenicAcid" to milligrams(NutritionRecord.PANTOTHENIC_ACID_TOTAL),
        "riboflavin" to milligrams(NutritionRecord.RIBOFLAVIN_TOTAL),
        "thiamin" to milligrams(NutritionRecord.THIAMIN_TOTAL),
        "calcium" to milligrams(NutritionRecord.CALCIUM_TOTAL),
        "chloride" to milligrams(NutritionRecord.CHLORIDE_TOTAL),
        "chromium" to micrograms(NutritionRecord.CHROMIUM_TOTAL),
        "copper" to micrograms(NutritionRecord.COPPER_TOTAL),
        "iodine" to micrograms(NutritionRecord.IODINE_TOTAL),
        "iron" to milligrams(NutritionRecord.IRON_TOTAL),
        "magnesium" to milligrams(NutritionRecord.MAGNESIUM_TOTAL),
        "manganese" to milligrams(NutritionRecord.MANGANESE_TOTAL),
        "molybdenum" to micrograms(NutritionRecord.MOLYBDENUM_TOTAL),
        "phosphorus" to milligrams(NutritionRecord.PHOSPHORUS_TOTAL),
        "potassium" to milligrams(NutritionRecord.POTASSIUM_TOTAL),
        "selenium" to micrograms(NutritionRecord.SELENIUM_TOTAL),
        "sodium" to milligrams(NutritionRecord.SODIUM_TOTAL),
        "zinc" to milligrams(NutritionRecord.ZINC_TOTAL),
    )
}

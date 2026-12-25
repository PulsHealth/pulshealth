package com.pulshealth.app.explore

import androidx.annotation.StringRes
import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import com.pulshealth.app.R
import com.pulshealth.app.types.TypeCategory
import com.pulshealth.app.types.category
import com.pulshealth.app.types.icon
import com.pulshealth.app.types.label
import com.pulshealth.app.types.title
import com.pulshealth.core.DailyRule
import com.pulshealth.core.Field
import com.pulshealth.core.Metric
import com.pulshealth.core.RecordType
import com.pulshealth.sync.HealthConnectSource
import com.pulshealth.sync.HealthField

/** What a type's page draws. */
enum class PageKind {
    /** Adds up: steps, calories, water. */
    AMOUNT,

    /** Goes up and down: heart rate, weight. */
    LEVEL,

    /** Time spent on something. */
    TIME,
    SLEEP,
    WORKOUTS,
    BLOOD_PRESSURE,

    /** Something logged now and then: a word, or only that it happened. */
    ENTRIES,
}

/**
 * A row of Explore and its page. Mostly one [part] of a [record], so a
 * nutrient is a row of its own although Health Connect knows only meals; null
 * where the record is shown whole.
 */
class ExploreType(val record: RecordType, val part: Field?) {
    val id: String = part?.metric?.key ?: record.name.lowercase()

    /** Health Connect's name for the record. */
    val type get() = record.wire
    val category: TypeCategory get() = record.category
    val icon: Int get() = record.icon
    val permission: String = HealthConnectSource.permission(record)
    val healthField get() = HealthField(record.wire, part?.name.orEmpty())

    val kind: PageKind = when {
        record == RecordType.SLEEP_SESSION -> PageKind.SLEEP
        record == RecordType.WORKOUT -> PageKind.WORKOUTS
        record == RecordType.BLOOD_PRESSURE -> PageKind.BLOOD_PRESSURE
        part?.metric?.daily == DailyRule.DURATION -> PageKind.TIME
        part?.unit == null -> PageKind.ENTRIES
        part.metric.daily == DailyRule.SUM -> PageKind.AMOUNT
        else -> PageKind.LEVEL
    }

    /** The unit Health Connect's number is read in. */
    val unit: String? get() = if (kind == PageKind.TIME) "s" else part?.unit

    @get:StringRes
    val about: Int
        get() = when (record) {
            RecordType.STEPS -> R.string.about_steps
            RecordType.DISTANCE -> R.string.about_distance
            RecordType.ELEVATION_GAINED -> R.string.about_elevation_gained
            RecordType.FLOORS_CLIMBED -> R.string.about_floors_climbed
            RecordType.WHEELCHAIR_PUSHES -> R.string.about_wheelchair_pushes
            RecordType.ACTIVE_CALORIES_BURNED -> R.string.about_active_energy
            RecordType.TOTAL_CALORIES_BURNED -> R.string.about_total_energy
            RecordType.STEPS_CADENCE -> R.string.about_step_cadence
            RecordType.SPEED -> R.string.about_speed
            RecordType.POWER -> R.string.about_power
            RecordType.CYCLING_PEDALING_CADENCE -> R.string.about_cycling_cadence
            RecordType.VO2_MAX -> R.string.about_vo2_max
            RecordType.ACTIVITY_INTENSITY -> R.string.about_activity_intensity
            RecordType.WORKOUT -> R.string.about_workouts
            RecordType.PLANNED_EXERCISE_SESSION -> R.string.about_planned_workouts
            RecordType.WEIGHT -> R.string.about_weight
            RecordType.HEIGHT -> R.string.about_height
            RecordType.BODY_FAT -> R.string.about_body_fat
            RecordType.LEAN_BODY_MASS -> R.string.about_lean_body_mass
            RecordType.BONE_MASS -> R.string.about_bone_mass
            RecordType.BODY_WATER_MASS -> R.string.about_body_water_mass
            RecordType.BASAL_METABOLIC_RATE -> R.string.about_basal_metabolic_rate
            RecordType.HEART_RATE -> R.string.about_heart_rate
            RecordType.RESTING_HEART_RATE -> R.string.about_resting_heart_rate
            RecordType.HEART_RATE_VARIABILITY_RMSSD -> R.string.about_hrv_rmssd
            RecordType.OXYGEN_SATURATION -> R.string.about_oxygen_saturation
            RecordType.RESPIRATORY_RATE -> R.string.about_respiratory_rate
            RecordType.BLOOD_PRESSURE -> R.string.about_blood_pressure
            RecordType.BLOOD_GLUCOSE -> R.string.about_blood_glucose
            RecordType.BODY_TEMPERATURE -> R.string.about_body_temperature
            RecordType.BASAL_BODY_TEMPERATURE -> R.string.about_basal_body_temperature
            RecordType.SKIN_TEMPERATURE -> R.string.about_skin_temperature_delta
            RecordType.SLEEP_SESSION -> R.string.about_sleep
            RecordType.HYDRATION -> R.string.about_hydration
            RecordType.NUTRITION -> when (part?.metric) {
                Metric.NUTRITION_ENERGY -> R.string.about_nutrition_energy
                Metric.NUTRITION_ENERGY_FROM_FAT -> R.string.about_nutrition_energy_from_fat
                Metric.NUTRITION_CAFFEINE -> R.string.about_nutrition_caffeine
                else -> R.string.about_nutrient
            }
            RecordType.MINDFULNESS_SESSION -> R.string.about_mindfulness
            RecordType.MENSTRUATION_FLOW -> R.string.about_menstruation_flow
            RecordType.MENSTRUATION_PERIOD -> R.string.about_menstruation_period
            RecordType.INTERMENSTRUAL_BLEEDING -> R.string.about_intermenstrual_bleeding
            RecordType.CERVICAL_MUCUS -> R.string.about_cervical_mucus
            RecordType.OVULATION_TEST -> R.string.about_ovulation_test
            RecordType.SEXUAL_ACTIVITY -> R.string.about_sexual_activity
        }
}

/** Everything Health Connect knows, in the vocabulary's order. */
val exploreTypes: List<ExploreType> = RecordType.entries.flatMap { record ->
    when (record) {
        RecordType.SLEEP_SESSION, RecordType.BLOOD_PRESSURE -> listOf(ExploreType(record, null))
        // The baseline says nothing without the changes from it.
        else -> record.fields.filter { it.metric != Metric.SKIN_TEMPERATURE_BASELINE }.map { ExploreType(record, it) }
            .ifEmpty { listOf(ExploreType(record, null)) }
    }
}

@Composable
fun ExploreType.title(): String = stringResource(part?.metric?.title ?: record.label)

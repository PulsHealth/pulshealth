package com.pulshealth.app.types

import androidx.annotation.DrawableRes
import androidx.annotation.StringRes
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import com.pulshealth.app.R
import com.pulshealth.core.Metric
import com.pulshealth.core.RecordType

/** How the app groups the types, in this order everywhere, as the iPhone app does. */
enum class TypeCategory(
    @StringRes val label: Int,
    @DrawableRes val icon: Int,
    private val light: Color,
    private val dark: Color,
) {
    ACTIVITY(R.string.category_activity, R.drawable.ic_local_fire_department, Color(0xFFFF9500), Color(0xFFFF9F0A)),
    BODY(R.string.category_body, R.drawable.ic_accessibility_new, Color(0xFFAF52DE), Color(0xFFBF5AF2)),
    HEART(R.string.category_heart, R.drawable.ic_favorite, Color(0xFFFF3B30), Color(0xFFFF453A)),
    RESPIRATORY(R.string.category_respiratory, R.drawable.ic_pulmonology, Color(0xFF32ADE6), Color(0xFF64D2FF)),
    SLEEP(R.string.category_sleep, R.drawable.ic_hotel, Color(0xFF00B5AD), Color(0xFF63E6E2)),
    WORKOUTS(R.string.category_workouts, R.drawable.ic_directions_run, Color(0xFF30B0C7), Color(0xFF40C8E0)),
    VITALS(R.string.category_vitals, R.drawable.ic_vital_signs, Color(0xFFFF2D55), Color(0xFFFF375F)),
    NUTRITION(R.string.category_nutrition, R.drawable.ic_nutrition, Color(0xFF34C759), Color(0xFF30D158)),
    CYCLE(R.string.category_cycle, R.drawable.ic_calendar_month, Color(0xFFCC5CA8), Color(0xFFCC5CA8)),
    OTHER(R.string.category_other, R.drawable.ic_grid_view, Color(0xFF5856D6), Color(0xFF5E5CE6)),
    ;

    val color: Color
        @Composable get() = if (isSystemInDarkTheme()) dark else light
}

private class Look(val category: TypeCategory, @StringRes val label: Int, @DrawableRes val icon: Int)

/** A `when`, so that a type added to the vocabulary does not build without a name here. */
private val RecordType.look: Look
    get() = when (this) {
        RecordType.STEPS -> Look(TypeCategory.ACTIVITY, R.string.type_steps, R.drawable.ic_steps)
        RecordType.DISTANCE -> Look(TypeCategory.ACTIVITY, R.string.type_distance, R.drawable.ic_distance)
        RecordType.ELEVATION_GAINED -> Look(TypeCategory.ACTIVITY, R.string.type_elevation_gained, R.drawable.ic_landscape)
        RecordType.FLOORS_CLIMBED -> Look(TypeCategory.ACTIVITY, R.string.type_floors_climbed, R.drawable.ic_stairs_2)
        RecordType.WHEELCHAIR_PUSHES -> Look(TypeCategory.ACTIVITY, R.string.type_wheelchair_pushes, R.drawable.ic_accessible_forward)
        RecordType.ACTIVE_CALORIES_BURNED -> Look(TypeCategory.ACTIVITY, R.string.type_active_calories_burned, R.drawable.ic_local_fire_department)
        RecordType.TOTAL_CALORIES_BURNED -> Look(TypeCategory.ACTIVITY, R.string.type_total_calories_burned, R.drawable.ic_metabolism)
        RecordType.STEPS_CADENCE -> Look(TypeCategory.ACTIVITY, R.string.type_steps_cadence, R.drawable.ic_cadence)
        RecordType.SPEED -> Look(TypeCategory.ACTIVITY, R.string.type_speed, R.drawable.ic_speed)
        RecordType.POWER -> Look(TypeCategory.ACTIVITY, R.string.type_power, R.drawable.ic_bolt)
        RecordType.CYCLING_PEDALING_CADENCE -> Look(TypeCategory.ACTIVITY, R.string.type_cycling_pedaling_cadence, R.drawable.ic_directions_bike)
        RecordType.VO2_MAX -> Look(TypeCategory.HEART, R.string.type_vo2_max, R.drawable.ic_vo2_max)
        RecordType.ACTIVITY_INTENSITY -> Look(TypeCategory.ACTIVITY, R.string.type_activity_intensity, R.drawable.ic_exercise)
        RecordType.WORKOUT -> Look(TypeCategory.WORKOUTS, R.string.type_workout, R.drawable.ic_directions_run)
        RecordType.WEIGHT -> Look(TypeCategory.BODY, R.string.type_weight, R.drawable.ic_monitor_weight)
        RecordType.HEIGHT -> Look(TypeCategory.BODY, R.string.type_height, R.drawable.ic_height)
        RecordType.BODY_FAT -> Look(TypeCategory.BODY, R.string.type_body_fat, R.drawable.ic_body_fat)
        RecordType.LEAN_BODY_MASS -> Look(TypeCategory.BODY, R.string.type_lean_body_mass, R.drawable.ic_body_system)
        RecordType.BONE_MASS -> Look(TypeCategory.BODY, R.string.type_bone_mass, R.drawable.ic_skeleton)
        RecordType.BODY_WATER_MASS -> Look(TypeCategory.BODY, R.string.type_body_water_mass, R.drawable.ic_humidity_percentage)
        RecordType.BASAL_METABOLIC_RATE -> Look(TypeCategory.BODY, R.string.type_basal_metabolic_rate, R.drawable.ic_metabolism)
        RecordType.HEART_RATE -> Look(TypeCategory.HEART, R.string.type_heart_rate, R.drawable.ic_ecg_heart)
        RecordType.RESTING_HEART_RATE -> Look(TypeCategory.HEART, R.string.type_resting_heart_rate, R.drawable.ic_cardiology)
        RecordType.HEART_RATE_VARIABILITY_RMSSD -> Look(TypeCategory.HEART, R.string.type_heart_rate_variability_rmssd, R.drawable.ic_ecg)
        RecordType.OXYGEN_SATURATION -> Look(TypeCategory.RESPIRATORY, R.string.type_oxygen_saturation, R.drawable.ic_oxygen_saturation)
        RecordType.RESPIRATORY_RATE -> Look(TypeCategory.RESPIRATORY, R.string.type_respiratory_rate, R.drawable.ic_respiratory_rate)
        RecordType.BLOOD_PRESSURE -> Look(TypeCategory.VITALS, R.string.type_blood_pressure, R.drawable.ic_blood_pressure)
        RecordType.BLOOD_GLUCOSE -> Look(TypeCategory.VITALS, R.string.type_blood_glucose, R.drawable.ic_glucose)
        RecordType.BODY_TEMPERATURE -> Look(TypeCategory.VITALS, R.string.type_body_temperature, R.drawable.ic_thermometer)
        RecordType.BASAL_BODY_TEMPERATURE -> Look(TypeCategory.CYCLE, R.string.type_basal_body_temperature, R.drawable.ic_thermometer)
        RecordType.SKIN_TEMPERATURE -> Look(TypeCategory.VITALS, R.string.type_skin_temperature, R.drawable.ic_dermatology)
        RecordType.SLEEP_SESSION -> Look(TypeCategory.SLEEP, R.string.type_sleep_session, R.drawable.ic_hotel)
        RecordType.HYDRATION -> Look(TypeCategory.NUTRITION, R.string.type_hydration, R.drawable.ic_water_full)
        RecordType.NUTRITION -> Look(TypeCategory.NUTRITION, R.string.type_nutrition, R.drawable.ic_restaurant)
        RecordType.MINDFULNESS_SESSION -> Look(TypeCategory.OTHER, R.string.type_mindfulness_session, R.drawable.ic_self_improvement)
        RecordType.MENSTRUATION_FLOW -> Look(TypeCategory.CYCLE, R.string.type_menstruation_flow, R.drawable.ic_water_drop)
        RecordType.INTERMENSTRUAL_BLEEDING -> Look(TypeCategory.CYCLE, R.string.type_intermenstrual_bleeding, R.drawable.ic_water_drop)
        RecordType.CERVICAL_MUCUS -> Look(TypeCategory.CYCLE, R.string.type_cervical_mucus, R.drawable.ic_gynecology)
        RecordType.OVULATION_TEST -> Look(TypeCategory.CYCLE, R.string.type_ovulation_test, R.drawable.ic_labs)
        RecordType.SEXUAL_ACTIVITY -> Look(TypeCategory.CYCLE, R.string.type_sexual_activity, R.drawable.ic_favorite)
        RecordType.MENSTRUATION_PERIOD -> Look(TypeCategory.CYCLE, R.string.type_menstruation_period, R.drawable.ic_menstrual_health)
        RecordType.PLANNED_EXERCISE_SESSION -> Look(TypeCategory.WORKOUTS, R.string.type_planned_exercise_session, R.drawable.ic_event)
    }

val RecordType.category: TypeCategory get() = look.category

@get:StringRes
val RecordType.label: Int get() = look.label

@get:DrawableRes
val RecordType.icon: Int get() = look.icon

/** What "Common Set" chooses, the iPhone's as far as Health Connect has it. */
val commonTypes = setOf(
    RecordType.STEPS,
    RecordType.DISTANCE,
    RecordType.ACTIVE_CALORIES_BURNED,
    RecordType.TOTAL_CALORIES_BURNED,
    RecordType.VO2_MAX,
    RecordType.WORKOUT,
    RecordType.WEIGHT,
    RecordType.HEART_RATE,
    RecordType.RESTING_HEART_RATE,
    RecordType.HEART_RATE_VARIABILITY_RMSSD,
    RecordType.OXYGEN_SATURATION,
    RecordType.RESPIRATORY_RATE,
    RecordType.SLEEP_SESSION,
)

private val typeOf: Map<Metric, RecordType> =
    RecordType.entries.flatMap { type -> type.fields.map { it.metric to type } }.toMap()

/** The type that brings this measurement: its permission, its category and its icon. */
val Metric.type: RecordType get() = typeOf.getValue(this)

val Metric.category: TypeCategory get() = type.category

@get:DrawableRes
val Metric.icon: Int get() = type.icon

/** The app's name for a measurement. `Metric.label` is the server's. */
@get:StringRes
val Metric.title: Int
    get() = when (this) {
        Metric.NUTRITION_ENERGY -> R.string.metric_nutrition_energy
        Metric.NUTRITION_ENERGY_FROM_FAT -> R.string.metric_nutrition_energy_from_fat
        Metric.NUTRITION_TOTAL_CARBOHYDRATE -> R.string.metric_nutrition_total_carbohydrate
        Metric.NUTRITION_SUGAR -> R.string.metric_nutrition_sugar
        Metric.NUTRITION_DIETARY_FIBER -> R.string.metric_nutrition_dietary_fiber
        Metric.NUTRITION_PROTEIN -> R.string.metric_nutrition_protein
        Metric.NUTRITION_TOTAL_FAT -> R.string.metric_nutrition_total_fat
        Metric.NUTRITION_SATURATED_FAT -> R.string.metric_nutrition_saturated_fat
        Metric.NUTRITION_UNSATURATED_FAT -> R.string.metric_nutrition_unsaturated_fat
        Metric.NUTRITION_MONOUNSATURATED_FAT -> R.string.metric_nutrition_monounsaturated_fat
        Metric.NUTRITION_POLYUNSATURATED_FAT -> R.string.metric_nutrition_polyunsaturated_fat
        Metric.NUTRITION_TRANS_FAT -> R.string.metric_nutrition_trans_fat
        Metric.NUTRITION_CHOLESTEROL -> R.string.metric_nutrition_cholesterol
        Metric.NUTRITION_CAFFEINE -> R.string.metric_nutrition_caffeine
        Metric.NUTRITION_VITAMIN_A -> R.string.metric_nutrition_vitamin_a
        Metric.NUTRITION_VITAMIN_B6 -> R.string.metric_nutrition_vitamin_b6
        Metric.NUTRITION_VITAMIN_B12 -> R.string.metric_nutrition_vitamin_b12
        Metric.NUTRITION_VITAMIN_C -> R.string.metric_nutrition_vitamin_c
        Metric.NUTRITION_VITAMIN_D -> R.string.metric_nutrition_vitamin_d
        Metric.NUTRITION_VITAMIN_E -> R.string.metric_nutrition_vitamin_e
        Metric.NUTRITION_VITAMIN_K -> R.string.metric_nutrition_vitamin_k
        Metric.NUTRITION_BIOTIN -> R.string.metric_nutrition_biotin
        Metric.NUTRITION_FOLATE -> R.string.metric_nutrition_folate
        Metric.NUTRITION_FOLIC_ACID -> R.string.metric_nutrition_folic_acid
        Metric.NUTRITION_NIACIN -> R.string.metric_nutrition_niacin
        Metric.NUTRITION_PANTOTHENIC_ACID -> R.string.metric_nutrition_pantothenic_acid
        Metric.NUTRITION_RIBOFLAVIN -> R.string.metric_nutrition_riboflavin
        Metric.NUTRITION_THIAMIN -> R.string.metric_nutrition_thiamin
        Metric.NUTRITION_CALCIUM -> R.string.metric_nutrition_calcium
        Metric.NUTRITION_CHLORIDE -> R.string.metric_nutrition_chloride
        Metric.NUTRITION_CHROMIUM -> R.string.metric_nutrition_chromium
        Metric.NUTRITION_COPPER -> R.string.metric_nutrition_copper
        Metric.NUTRITION_IODINE -> R.string.metric_nutrition_iodine
        Metric.NUTRITION_IRON -> R.string.metric_nutrition_iron
        Metric.NUTRITION_MAGNESIUM -> R.string.metric_nutrition_magnesium
        Metric.NUTRITION_MANGANESE -> R.string.metric_nutrition_manganese
        Metric.NUTRITION_MOLYBDENUM -> R.string.metric_nutrition_molybdenum
        Metric.NUTRITION_PHOSPHORUS -> R.string.metric_nutrition_phosphorus
        Metric.NUTRITION_POTASSIUM -> R.string.metric_nutrition_potassium
        Metric.NUTRITION_SELENIUM -> R.string.metric_nutrition_selenium
        Metric.NUTRITION_SODIUM -> R.string.metric_nutrition_sodium
        Metric.NUTRITION_ZINC -> R.string.metric_nutrition_zinc
        Metric.BLOOD_PRESSURE_SYSTOLIC -> R.string.metric_blood_pressure_systolic
        Metric.BLOOD_PRESSURE_DIASTOLIC -> R.string.metric_blood_pressure_diastolic
        Metric.SKIN_TEMPERATURE_BASELINE -> R.string.metric_skin_temperature_baseline
        Metric.SKIN_TEMPERATURE_DELTA -> R.string.metric_skin_temperature_delta
        Metric.SLEEP_STAGE -> R.string.metric_sleep_stage
        else -> type.label
    }

package com.pulshealth.sync

import androidx.health.connect.client.records.ActivityIntensityRecord
import androidx.health.connect.client.records.BloodGlucoseRecord
import androidx.health.connect.client.records.BloodPressureRecord
import androidx.health.connect.client.records.BodyTemperatureMeasurementLocation
import androidx.health.connect.client.records.CervicalMucusRecord
import androidx.health.connect.client.records.ExerciseSegment
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.MealType
import androidx.health.connect.client.records.MenstruationFlowRecord
import androidx.health.connect.client.records.MindfulnessSessionRecord
import androidx.health.connect.client.records.OvulationTestRecord
import androidx.health.connect.client.records.PlannedExerciseStep
import androidx.health.connect.client.records.SexualActivityRecord
import androidx.health.connect.client.records.SkinTemperatureRecord
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.records.Vo2MaxRecord
import androidx.health.connect.client.records.metadata.Device

/**
 * The names behind Health Connect's numbers. Numbers never leave the phone:
 * the library and Android itself number the same names differently.
 */
internal object Names {
    fun workout(type: Int): String = workouts[type] ?: "unknown_$type"

    fun segment(type: Int): String = segments[type] ?: "unknown_$type"

    // Smaller lists. A value that is not here is new, or means "unknown".

    val sleepStages = mapOf(
        SleepSessionRecord.STAGE_TYPE_UNKNOWN to "unknown",
        SleepSessionRecord.STAGE_TYPE_AWAKE to "awake",
        SleepSessionRecord.STAGE_TYPE_SLEEPING to "asleep",
        SleepSessionRecord.STAGE_TYPE_OUT_OF_BED to "out_of_bed",
        SleepSessionRecord.STAGE_TYPE_LIGHT to "light",
        SleepSessionRecord.STAGE_TYPE_DEEP to "deep",
        SleepSessionRecord.STAGE_TYPE_REM to "rem",
        SleepSessionRecord.STAGE_TYPE_AWAKE_IN_BED to "awake_in_bed",
    )

    val intensities = mapOf(
        ActivityIntensityRecord.ACTIVITY_INTENSITY_TYPE_MODERATE to "moderate",
        ActivityIntensityRecord.ACTIVITY_INTENSITY_TYPE_VIGOROUS to "vigorous",
    )

    val mindfulness = mapOf(
        MindfulnessSessionRecord.MINDFULNESS_SESSION_TYPE_UNKNOWN to "unknown",
        MindfulnessSessionRecord.MINDFULNESS_SESSION_TYPE_MEDITATION to "meditation",
        MindfulnessSessionRecord.MINDFULNESS_SESSION_TYPE_BREATHING to "breathing",
        MindfulnessSessionRecord.MINDFULNESS_SESSION_TYPE_MUSIC to "music",
        MindfulnessSessionRecord.MINDFULNESS_SESSION_TYPE_MOVEMENT to "movement",
        MindfulnessSessionRecord.MINDFULNESS_SESSION_TYPE_UNGUIDED to "unguided",
    )

    val flows = mapOf(
        MenstruationFlowRecord.FLOW_UNKNOWN to "unknown",
        MenstruationFlowRecord.FLOW_LIGHT to "light",
        MenstruationFlowRecord.FLOW_MEDIUM to "medium",
        MenstruationFlowRecord.FLOW_HEAVY to "heavy",
    )

    val mucusAppearances = mapOf(
        CervicalMucusRecord.APPEARANCE_UNKNOWN to "unknown",
        CervicalMucusRecord.APPEARANCE_DRY to "dry",
        CervicalMucusRecord.APPEARANCE_STICKY to "sticky",
        CervicalMucusRecord.APPEARANCE_CREAMY to "creamy",
        CervicalMucusRecord.APPEARANCE_WATERY to "watery",
        CervicalMucusRecord.APPEARANCE_EGG_WHITE to "egg_white",
        CervicalMucusRecord.APPEARANCE_UNUSUAL to "unusual",
    )

    val mucusSensations = mapOf(
        CervicalMucusRecord.SENSATION_LIGHT to "light",
        CervicalMucusRecord.SENSATION_MEDIUM to "medium",
        CervicalMucusRecord.SENSATION_HEAVY to "heavy",
    )

    val ovulationResults = mapOf(
        OvulationTestRecord.RESULT_INCONCLUSIVE to "inconclusive",
        OvulationTestRecord.RESULT_POSITIVE to "positive",
        OvulationTestRecord.RESULT_HIGH to "high",
        OvulationTestRecord.RESULT_NEGATIVE to "negative",
    )

    val protection = mapOf(
        SexualActivityRecord.PROTECTION_USED_UNKNOWN to "unknown",
        SexualActivityRecord.PROTECTION_USED_PROTECTED to "protected",
        SexualActivityRecord.PROTECTION_USED_UNPROTECTED to "unprotected",
    )

    val meals = mapOf(
        MealType.MEAL_TYPE_BREAKFAST to "breakfast",
        MealType.MEAL_TYPE_LUNCH to "lunch",
        MealType.MEAL_TYPE_DINNER to "dinner",
        MealType.MEAL_TYPE_SNACK to "snack",
    )

    val relationsToMeal = mapOf(
        BloodGlucoseRecord.RELATION_TO_MEAL_GENERAL to "general",
        BloodGlucoseRecord.RELATION_TO_MEAL_FASTING to "fasting",
        BloodGlucoseRecord.RELATION_TO_MEAL_BEFORE_MEAL to "before_meal",
        BloodGlucoseRecord.RELATION_TO_MEAL_AFTER_MEAL to "after_meal",
    )

    val specimens = mapOf(
        BloodGlucoseRecord.SPECIMEN_SOURCE_INTERSTITIAL_FLUID to "interstitial_fluid",
        BloodGlucoseRecord.SPECIMEN_SOURCE_CAPILLARY_BLOOD to "capillary_blood",
        BloodGlucoseRecord.SPECIMEN_SOURCE_PLASMA to "plasma",
        BloodGlucoseRecord.SPECIMEN_SOURCE_SERUM to "serum",
        BloodGlucoseRecord.SPECIMEN_SOURCE_TEARS to "tears",
        BloodGlucoseRecord.SPECIMEN_SOURCE_WHOLE_BLOOD to "whole_blood",
    )

    val bodyPositions = mapOf(
        BloodPressureRecord.BODY_POSITION_STANDING_UP to "standing_up",
        BloodPressureRecord.BODY_POSITION_SITTING_DOWN to "sitting_down",
        BloodPressureRecord.BODY_POSITION_LYING_DOWN to "lying_down",
        BloodPressureRecord.BODY_POSITION_RECLINING to "reclining",
    )

    val cuffLocations = mapOf(
        BloodPressureRecord.MEASUREMENT_LOCATION_LEFT_WRIST to "left_wrist",
        BloodPressureRecord.MEASUREMENT_LOCATION_RIGHT_WRIST to "right_wrist",
        BloodPressureRecord.MEASUREMENT_LOCATION_LEFT_UPPER_ARM to "left_upper_arm",
        BloodPressureRecord.MEASUREMENT_LOCATION_RIGHT_UPPER_ARM to "right_upper_arm",
    )

    val temperatureLocations = mapOf(
        BodyTemperatureMeasurementLocation.MEASUREMENT_LOCATION_ARMPIT to "armpit",
        BodyTemperatureMeasurementLocation.MEASUREMENT_LOCATION_FINGER to "finger",
        BodyTemperatureMeasurementLocation.MEASUREMENT_LOCATION_FOREHEAD to "forehead",
        BodyTemperatureMeasurementLocation.MEASUREMENT_LOCATION_MOUTH to "mouth",
        BodyTemperatureMeasurementLocation.MEASUREMENT_LOCATION_RECTUM to "rectum",
        BodyTemperatureMeasurementLocation.MEASUREMENT_LOCATION_TEMPORAL_ARTERY to "temporal_artery",
        BodyTemperatureMeasurementLocation.MEASUREMENT_LOCATION_TOE to "toe",
        BodyTemperatureMeasurementLocation.MEASUREMENT_LOCATION_EAR to "ear",
        BodyTemperatureMeasurementLocation.MEASUREMENT_LOCATION_WRIST to "wrist",
        BodyTemperatureMeasurementLocation.MEASUREMENT_LOCATION_VAGINA to "vagina",
    )

    val skinLocations = mapOf(
        SkinTemperatureRecord.MEASUREMENT_LOCATION_FINGER to "finger",
        SkinTemperatureRecord.MEASUREMENT_LOCATION_TOE to "toe",
        SkinTemperatureRecord.MEASUREMENT_LOCATION_WRIST to "wrist",
    )

    val vo2Methods = mapOf(
        Vo2MaxRecord.MEASUREMENT_METHOD_OTHER to "other",
        Vo2MaxRecord.MEASUREMENT_METHOD_METABOLIC_CART to "metabolic_cart",
        Vo2MaxRecord.MEASUREMENT_METHOD_HEART_RATE_RATIO to "heart_rate_ratio",
        Vo2MaxRecord.MEASUREMENT_METHOD_COOPER_TEST to "cooper_test",
        Vo2MaxRecord.MEASUREMENT_METHOD_MULTISTAGE_FITNESS_TEST to "multistage_fitness_test",
        Vo2MaxRecord.MEASUREMENT_METHOD_ROCKPORT_FITNESS_TEST to "rockport_fitness_test",
    )

    val phases = mapOf(
        PlannedExerciseStep.EXERCISE_PHASE_WARMUP to "warmup",
        PlannedExerciseStep.EXERCISE_PHASE_REST to "rest",
        PlannedExerciseStep.EXERCISE_PHASE_ACTIVE to "active",
        PlannedExerciseStep.EXERCISE_PHASE_COOLDOWN to "cooldown",
        PlannedExerciseStep.EXERCISE_PHASE_RECOVERY to "recovery",
    )

    val devices = mapOf(
        Device.TYPE_WATCH to "watch",
        Device.TYPE_PHONE to "phone",
        Device.TYPE_SCALE to "scale",
        Device.TYPE_RING to "ring",
        Device.TYPE_HEAD_MOUNTED to "head_mounted",
        Device.TYPE_FITNESS_BAND to "fitness_band",
        Device.TYPE_CHEST_STRAP to "chest_strap",
        Device.TYPE_SMART_DISPLAY to "smart_display",
        Device.TYPE_CONSUMER_MEDICAL_DEVICE to "consumer_medical_device",
        Device.TYPE_GLASSES to "glasses",
        Device.TYPE_HEARABLE to "hearable",
        Device.TYPE_FITNESS_MACHINE to "fitness_machine",
        Device.TYPE_FITNESS_EQUIPMENT to "fitness_equipment",
        Device.TYPE_PORTABLE_COMPUTER to "portable_computer",
        Device.TYPE_METER to "meter",
    )

    private val workouts = mapOf(
        ExerciseSessionRecord.EXERCISE_TYPE_OTHER_WORKOUT to "other_workout",
        ExerciseSessionRecord.EXERCISE_TYPE_BADMINTON to "badminton",
        ExerciseSessionRecord.EXERCISE_TYPE_BASEBALL to "baseball",
        ExerciseSessionRecord.EXERCISE_TYPE_BASKETBALL to "basketball",
        ExerciseSessionRecord.EXERCISE_TYPE_BIKING to "biking",
        ExerciseSessionRecord.EXERCISE_TYPE_BIKING_STATIONARY to "biking_stationary",
        ExerciseSessionRecord.EXERCISE_TYPE_BOOT_CAMP to "boot_camp",
        ExerciseSessionRecord.EXERCISE_TYPE_BOXING to "boxing",
        ExerciseSessionRecord.EXERCISE_TYPE_CALISTHENICS to "calisthenics",
        ExerciseSessionRecord.EXERCISE_TYPE_CRICKET to "cricket",
        ExerciseSessionRecord.EXERCISE_TYPE_DANCING to "dancing",
        ExerciseSessionRecord.EXERCISE_TYPE_ELLIPTICAL to "elliptical",
        ExerciseSessionRecord.EXERCISE_TYPE_EXERCISE_CLASS to "exercise_class",
        ExerciseSessionRecord.EXERCISE_TYPE_FENCING to "fencing",
        ExerciseSessionRecord.EXERCISE_TYPE_FOOTBALL_AMERICAN to "football_american",
        ExerciseSessionRecord.EXERCISE_TYPE_FOOTBALL_AUSTRALIAN to "football_australian",
        ExerciseSessionRecord.EXERCISE_TYPE_FRISBEE_DISC to "frisbee_disc",
        ExerciseSessionRecord.EXERCISE_TYPE_GOLF to "golf",
        ExerciseSessionRecord.EXERCISE_TYPE_GUIDED_BREATHING to "guided_breathing",
        ExerciseSessionRecord.EXERCISE_TYPE_GYMNASTICS to "gymnastics",
        ExerciseSessionRecord.EXERCISE_TYPE_HANDBALL to "handball",
        ExerciseSessionRecord.EXERCISE_TYPE_HIGH_INTENSITY_INTERVAL_TRAINING to "high_intensity_interval_training",
        ExerciseSessionRecord.EXERCISE_TYPE_HIKING to "hiking",
        ExerciseSessionRecord.EXERCISE_TYPE_ICE_HOCKEY to "ice_hockey",
        ExerciseSessionRecord.EXERCISE_TYPE_ICE_SKATING to "ice_skating",
        ExerciseSessionRecord.EXERCISE_TYPE_MARTIAL_ARTS to "martial_arts",
        ExerciseSessionRecord.EXERCISE_TYPE_PADDLING to "paddling",
        ExerciseSessionRecord.EXERCISE_TYPE_PARAGLIDING to "paragliding",
        ExerciseSessionRecord.EXERCISE_TYPE_PILATES to "pilates",
        ExerciseSessionRecord.EXERCISE_TYPE_RACQUETBALL to "racquetball",
        ExerciseSessionRecord.EXERCISE_TYPE_ROCK_CLIMBING to "rock_climbing",
        ExerciseSessionRecord.EXERCISE_TYPE_ROLLER_HOCKEY to "roller_hockey",
        ExerciseSessionRecord.EXERCISE_TYPE_ROWING to "rowing",
        ExerciseSessionRecord.EXERCISE_TYPE_ROWING_MACHINE to "rowing_machine",
        ExerciseSessionRecord.EXERCISE_TYPE_RUGBY to "rugby",
        ExerciseSessionRecord.EXERCISE_TYPE_RUNNING to "running",
        ExerciseSessionRecord.EXERCISE_TYPE_RUNNING_TREADMILL to "running_treadmill",
        ExerciseSessionRecord.EXERCISE_TYPE_SAILING to "sailing",
        ExerciseSessionRecord.EXERCISE_TYPE_SCUBA_DIVING to "scuba_diving",
        ExerciseSessionRecord.EXERCISE_TYPE_SKATING to "skating",
        ExerciseSessionRecord.EXERCISE_TYPE_SKIING to "skiing",
        ExerciseSessionRecord.EXERCISE_TYPE_SNOWBOARDING to "snowboarding",
        ExerciseSessionRecord.EXERCISE_TYPE_SNOWSHOEING to "snowshoeing",
        ExerciseSessionRecord.EXERCISE_TYPE_SOCCER to "soccer",
        ExerciseSessionRecord.EXERCISE_TYPE_SOFTBALL to "softball",
        ExerciseSessionRecord.EXERCISE_TYPE_SQUASH to "squash",
        ExerciseSessionRecord.EXERCISE_TYPE_STAIR_CLIMBING to "stair_climbing",
        ExerciseSessionRecord.EXERCISE_TYPE_STAIR_CLIMBING_MACHINE to "stair_climbing_machine",
        ExerciseSessionRecord.EXERCISE_TYPE_STRENGTH_TRAINING to "strength_training",
        ExerciseSessionRecord.EXERCISE_TYPE_STRETCHING to "stretching",
        ExerciseSessionRecord.EXERCISE_TYPE_SURFING to "surfing",
        ExerciseSessionRecord.EXERCISE_TYPE_SWIMMING_OPEN_WATER to "swimming_open_water",
        ExerciseSessionRecord.EXERCISE_TYPE_SWIMMING_POOL to "swimming_pool",
        ExerciseSessionRecord.EXERCISE_TYPE_TABLE_TENNIS to "table_tennis",
        ExerciseSessionRecord.EXERCISE_TYPE_TENNIS to "tennis",
        ExerciseSessionRecord.EXERCISE_TYPE_VOLLEYBALL to "volleyball",
        ExerciseSessionRecord.EXERCISE_TYPE_WALKING to "walking",
        ExerciseSessionRecord.EXERCISE_TYPE_WATER_POLO to "water_polo",
        ExerciseSessionRecord.EXERCISE_TYPE_WEIGHTLIFTING to "weightlifting",
        ExerciseSessionRecord.EXERCISE_TYPE_WHEELCHAIR to "wheelchair",
        ExerciseSessionRecord.EXERCISE_TYPE_YOGA to "yoga",
    )

    private val segments = mapOf(
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_UNKNOWN to "unknown",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_ARM_CURL to "arm_curl",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_BACK_EXTENSION to "back_extension",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_BALL_SLAM to "ball_slam",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_BARBELL_SHOULDER_PRESS to "barbell_shoulder_press",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_BENCH_PRESS to "bench_press",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_BENCH_SIT_UP to "bench_sit_up",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_BIKING to "biking",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_BIKING_STATIONARY to "biking_stationary",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_BURPEE to "burpee",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_CRUNCH to "crunch",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_DEADLIFT to "deadlift",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_DOUBLE_ARM_TRICEPS_EXTENSION to "double_arm_triceps_extension",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_DUMBBELL_CURL_LEFT_ARM to "dumbbell_curl_left_arm",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_DUMBBELL_CURL_RIGHT_ARM to "dumbbell_curl_right_arm",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_DUMBBELL_FRONT_RAISE to "dumbbell_front_raise",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_DUMBBELL_LATERAL_RAISE to "dumbbell_lateral_raise",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_DUMBBELL_ROW to "dumbbell_row",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_DUMBBELL_TRICEPS_EXTENSION_LEFT_ARM to "dumbbell_triceps_extension_left_arm",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_DUMBBELL_TRICEPS_EXTENSION_RIGHT_ARM to "dumbbell_triceps_extension_right_arm",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_DUMBBELL_TRICEPS_EXTENSION_TWO_ARM to "dumbbell_triceps_extension_two_arm",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_ELLIPTICAL to "elliptical",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_FORWARD_TWIST to "forward_twist",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_FRONT_RAISE to "front_raise",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_HIGH_INTENSITY_INTERVAL_TRAINING to "high_intensity_interval_training",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_HIP_THRUST to "hip_thrust",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_HULA_HOOP to "hula_hoop",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_JUMPING_JACK to "jumping_jack",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_JUMP_ROPE to "jump_rope",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_KETTLEBELL_SWING to "kettlebell_swing",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_LATERAL_RAISE to "lateral_raise",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_LAT_PULL_DOWN to "lat_pull_down",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_LEG_CURL to "leg_curl",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_LEG_EXTENSION to "leg_extension",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_LEG_PRESS to "leg_press",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_LEG_RAISE to "leg_raise",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_LUNGE to "lunge",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_MOUNTAIN_CLIMBER to "mountain_climber",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_OTHER_WORKOUT to "other_workout",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_PAUSE to "pause",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_PILATES to "pilates",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_PLANK to "plank",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_PULL_UP to "pull_up",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_PUNCH to "punch",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_REST to "rest",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_ROWING_MACHINE to "rowing_machine",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_RUNNING to "running",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_RUNNING_TREADMILL to "running_treadmill",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_SHOULDER_PRESS to "shoulder_press",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_SINGLE_ARM_TRICEPS_EXTENSION to "single_arm_triceps_extension",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_SIT_UP to "sit_up",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_SQUAT to "squat",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_STAIR_CLIMBING to "stair_climbing",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_STAIR_CLIMBING_MACHINE to "stair_climbing_machine",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_STRETCHING to "stretching",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_SWIMMING_BACKSTROKE to "swimming_backstroke",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_SWIMMING_BREASTSTROKE to "swimming_breaststroke",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_SWIMMING_BUTTERFLY to "swimming_butterfly",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_SWIMMING_FREESTYLE to "swimming_freestyle",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_SWIMMING_MIXED to "swimming_mixed",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_SWIMMING_OPEN_WATER to "swimming_open_water",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_SWIMMING_OTHER to "swimming_other",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_SWIMMING_POOL to "swimming_pool",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_UPPER_TWIST to "upper_twist",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_WALKING to "walking",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_WEIGHTLIFTING to "weightlifting",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_WHEELCHAIR to "wheelchair",
        ExerciseSegment.EXERCISE_SEGMENT_TYPE_YOGA to "yoga",
    )
}

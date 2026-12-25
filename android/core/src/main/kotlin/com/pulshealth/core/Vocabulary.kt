package com.pulshealth.core

// Made by scripts/gen-metrics-kotlin.py from docs/protocol/metrics.json. Never edit it by hand.

/** How many readings of a day become one number. */
enum class DailyRule { SUM, MEAN, LAST, DURATION, MAX, NONE }

enum class MetricGroup { ACTIVITY, HEART, BODY, RESPIRATORY, VITALS, CYCLE, SLEEP, NUTRITION, OTHER }

enum class RecordShape { INTERVAL, SERIES, INSTANT, SESSION }

/** What PulsHealth calls each measurement, whichever phone it comes from. */
enum class Metric(
    val id: Int,
    val key: String,
    val label: String,
    /** Null for a state, such as a sleep stage. */
    val unit: String?,
    val daily: DailyRule,
    val group: MetricGroup,
    /** The number the server keeps for each state's name. */
    val states: Map<String, Int> = emptyMap(),
    /** Apple Health's names for the same measurement, or for its nearest one. */
    val apple: Set<String> = emptySet(),
    /** Apple's are only the nearest: a value of one is not a value of the other. */
    val related: Boolean = false,
) {
    STEPS(1, "steps", "Steps", "count", DailyRule.SUM, MetricGroup.ACTIVITY, apple = setOf("HKQuantityTypeIdentifierStepCount")),
    DISTANCE(2, "distance", "Distance, any movement", "m", DailyRule.SUM, MetricGroup.ACTIVITY, apple = setOf("HKQuantityTypeIdentifierDistanceWalkingRunning", "HKQuantityTypeIdentifierDistanceCycling", "HKQuantityTypeIdentifierDistanceSwimming", "HKQuantityTypeIdentifierDistanceWheelchair", "HKQuantityTypeIdentifierDistanceDownhillSnowSports", "HKQuantityTypeIdentifierDistanceCrossCountrySkiing", "HKQuantityTypeIdentifierDistancePaddleSports", "HKQuantityTypeIdentifierDistanceRowing", "HKQuantityTypeIdentifierDistanceSkatingSports"), related = true),
    ELEVATION_GAINED(3, "elevation_gained", "Elevation gained", "m", DailyRule.SUM, MetricGroup.ACTIVITY),
    FLOORS_CLIMBED(4, "floors_climbed", "Floors climbed", "count", DailyRule.SUM, MetricGroup.ACTIVITY, apple = setOf("HKQuantityTypeIdentifierFlightsClimbed")),
    WHEELCHAIR_PUSHES(5, "wheelchair_pushes", "Wheelchair pushes", "count", DailyRule.SUM, MetricGroup.ACTIVITY, apple = setOf("HKQuantityTypeIdentifierPushCount")),
    ACTIVE_ENERGY(6, "active_energy", "Active calories", "kcal", DailyRule.SUM, MetricGroup.ACTIVITY, apple = setOf("HKQuantityTypeIdentifierActiveEnergyBurned")),
    TOTAL_ENERGY(7, "total_energy", "Total calories", "kcal", DailyRule.SUM, MetricGroup.ACTIVITY),
    STEP_CADENCE(8, "step_cadence", "Step cadence", "count/min", DailyRule.MEAN, MetricGroup.ACTIVITY),
    SPEED(9, "speed", "Speed, any movement", "m/s", DailyRule.MEAN, MetricGroup.ACTIVITY, apple = setOf("HKQuantityTypeIdentifierRunningSpeed", "HKQuantityTypeIdentifierCyclingSpeed", "HKQuantityTypeIdentifierCrossCountrySkiingSpeed", "HKQuantityTypeIdentifierPaddleSportsSpeed", "HKQuantityTypeIdentifierRowingSpeed", "HKQuantityTypeIdentifierWalkingSpeed"), related = true),
    POWER(10, "power", "Power, any movement", "W", DailyRule.MEAN, MetricGroup.ACTIVITY, apple = setOf("HKQuantityTypeIdentifierCyclingPower", "HKQuantityTypeIdentifierRunningPower"), related = true),
    CYCLING_CADENCE(11, "cycling_cadence", "Cycling cadence", "count/min", DailyRule.MEAN, MetricGroup.ACTIVITY, apple = setOf("HKQuantityTypeIdentifierCyclingCadence")),
    VO2_MAX(12, "vo2_max", "VO2 max", "ml/kg*min", DailyRule.LAST, MetricGroup.HEART, apple = setOf("HKQuantityTypeIdentifierVO2Max")),
    ACTIVITY_INTENSITY(13, "activity_intensity", "Activity intensity", null, DailyRule.DURATION, MetricGroup.ACTIVITY, mapOf("moderate" to 1, "vigorous" to 2), apple = setOf("HKQuantityTypeIdentifierAppleExerciseTime"), related = true),
    WEIGHT(14, "weight", "Weight", "kg", DailyRule.LAST, MetricGroup.BODY, apple = setOf("HKQuantityTypeIdentifierBodyMass")),
    HEIGHT(15, "height", "Height", "m", DailyRule.LAST, MetricGroup.BODY, apple = setOf("HKQuantityTypeIdentifierHeight")),
    BODY_FAT(16, "body_fat", "Body fat", "%", DailyRule.LAST, MetricGroup.BODY, apple = setOf("HKQuantityTypeIdentifierBodyFatPercentage")),
    LEAN_BODY_MASS(17, "lean_body_mass", "Lean body mass", "kg", DailyRule.LAST, MetricGroup.BODY, apple = setOf("HKQuantityTypeIdentifierLeanBodyMass")),
    BONE_MASS(18, "bone_mass", "Bone mass", "kg", DailyRule.LAST, MetricGroup.BODY),
    BODY_WATER_MASS(19, "body_water_mass", "Body water", "kg", DailyRule.LAST, MetricGroup.BODY),
    BASAL_METABOLIC_RATE(20, "basal_metabolic_rate", "Basal metabolic rate", "kcal/day", DailyRule.LAST, MetricGroup.BODY, apple = setOf("HKQuantityTypeIdentifierBasalEnergyBurned"), related = true),
    HEART_RATE(21, "heart_rate", "Heart rate", "count/min", DailyRule.MEAN, MetricGroup.HEART, apple = setOf("HKQuantityTypeIdentifierHeartRate")),
    RESTING_HEART_RATE(22, "resting_heart_rate", "Resting heart rate", "count/min", DailyRule.LAST, MetricGroup.HEART, apple = setOf("HKQuantityTypeIdentifierRestingHeartRate")),
    HRV_RMSSD(23, "hrv_rmssd", "Heart rate variability (RMSSD)", "ms", DailyRule.MEAN, MetricGroup.HEART, apple = setOf("HKQuantityTypeIdentifierHeartRateVariabilityRMSSD")),
    OXYGEN_SATURATION(24, "oxygen_saturation", "Blood oxygen", "%", DailyRule.MEAN, MetricGroup.RESPIRATORY, apple = setOf("HKQuantityTypeIdentifierOxygenSaturation")),
    RESPIRATORY_RATE(25, "respiratory_rate", "Respiratory rate", "count/min", DailyRule.MEAN, MetricGroup.RESPIRATORY, apple = setOf("HKQuantityTypeIdentifierRespiratoryRate")),
    BLOOD_PRESSURE_SYSTOLIC(26, "blood_pressure_systolic", "Blood pressure, systolic", "mmHg", DailyRule.MEAN, MetricGroup.VITALS, apple = setOf("HKQuantityTypeIdentifierBloodPressureSystolic")),
    BLOOD_PRESSURE_DIASTOLIC(27, "blood_pressure_diastolic", "Blood pressure, diastolic", "mmHg", DailyRule.MEAN, MetricGroup.VITALS, apple = setOf("HKQuantityTypeIdentifierBloodPressureDiastolic")),
    BLOOD_GLUCOSE(28, "blood_glucose", "Blood glucose", "mg/dL", DailyRule.MEAN, MetricGroup.VITALS, apple = setOf("HKQuantityTypeIdentifierBloodGlucose")),
    BODY_TEMPERATURE(29, "body_temperature", "Body temperature", "degC", DailyRule.MEAN, MetricGroup.VITALS, apple = setOf("HKQuantityTypeIdentifierBodyTemperature")),
    BASAL_BODY_TEMPERATURE(30, "basal_body_temperature", "Basal body temperature", "degC", DailyRule.LAST, MetricGroup.CYCLE, apple = setOf("HKQuantityTypeIdentifierBasalBodyTemperature")),
    SKIN_TEMPERATURE_BASELINE(31, "skin_temperature_baseline", "Skin temperature baseline", "degC", DailyRule.LAST, MetricGroup.VITALS, apple = setOf("HKQuantityTypeIdentifierAppleSleepingWristTemperature"), related = true),
    SKIN_TEMPERATURE_DELTA(32, "skin_temperature_delta", "Skin temperature change", "degC", DailyRule.MEAN, MetricGroup.VITALS),
    SLEEP_STAGE(33, "sleep_stage", "Sleep stage", null, DailyRule.DURATION, MetricGroup.SLEEP, mapOf("unknown" to 0, "awake" to 1, "asleep" to 2, "out_of_bed" to 3, "light" to 4, "deep" to 5, "rem" to 6, "awake_in_bed" to 7), apple = setOf("HKCategoryTypeIdentifierSleepAnalysis")),
    HYDRATION(34, "hydration", "Water", "mL", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryWater")),
    NUTRITION_ENERGY(35, "nutrition_energy", "Energy eaten", "kcal", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryEnergyConsumed")),
    NUTRITION_ENERGY_FROM_FAT(36, "nutrition_energy_from_fat", "Energy from fat", "kcal", DailyRule.SUM, MetricGroup.NUTRITION),
    NUTRITION_TOTAL_CARBOHYDRATE(37, "nutrition_total_carbohydrate", "Carbohydrates", "g", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryCarbohydrates")),
    NUTRITION_SUGAR(38, "nutrition_sugar", "Sugar", "g", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietarySugar")),
    NUTRITION_DIETARY_FIBER(39, "nutrition_dietary_fiber", "Fiber", "g", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryFiber")),
    NUTRITION_PROTEIN(40, "nutrition_protein", "Protein", "g", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryProtein")),
    NUTRITION_TOTAL_FAT(41, "nutrition_total_fat", "Total fat", "g", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryFatTotal")),
    NUTRITION_SATURATED_FAT(42, "nutrition_saturated_fat", "Saturated fat", "g", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryFatSaturated")),
    NUTRITION_UNSATURATED_FAT(43, "nutrition_unsaturated_fat", "Unsaturated fat", "g", DailyRule.SUM, MetricGroup.NUTRITION),
    NUTRITION_MONOUNSATURATED_FAT(44, "nutrition_monounsaturated_fat", "Monounsaturated fat", "g", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryFatMonounsaturated")),
    NUTRITION_POLYUNSATURATED_FAT(45, "nutrition_polyunsaturated_fat", "Polyunsaturated fat", "g", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryFatPolyunsaturated")),
    NUTRITION_TRANS_FAT(46, "nutrition_trans_fat", "Trans fat", "g", DailyRule.SUM, MetricGroup.NUTRITION),
    NUTRITION_CHOLESTEROL(47, "nutrition_cholesterol", "Cholesterol", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryCholesterol")),
    NUTRITION_CAFFEINE(48, "nutrition_caffeine", "Caffeine", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryCaffeine")),
    NUTRITION_VITAMIN_A(49, "nutrition_vitamin_a", "Vitamin A", "mcg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryVitaminA")),
    NUTRITION_VITAMIN_B6(50, "nutrition_vitamin_b6", "Vitamin B6", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryVitaminB6")),
    NUTRITION_VITAMIN_B12(51, "nutrition_vitamin_b12", "Vitamin B12", "mcg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryVitaminB12")),
    NUTRITION_VITAMIN_C(52, "nutrition_vitamin_c", "Vitamin C", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryVitaminC")),
    NUTRITION_VITAMIN_D(53, "nutrition_vitamin_d", "Vitamin D", "mcg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryVitaminD")),
    NUTRITION_VITAMIN_E(54, "nutrition_vitamin_e", "Vitamin E", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryVitaminE")),
    NUTRITION_VITAMIN_K(55, "nutrition_vitamin_k", "Vitamin K", "mcg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryVitaminK")),
    NUTRITION_BIOTIN(56, "nutrition_biotin", "Biotin", "mcg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryBiotin")),
    NUTRITION_FOLATE(57, "nutrition_folate", "Folate", "mcg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryFolate")),
    NUTRITION_FOLIC_ACID(58, "nutrition_folic_acid", "Folic acid", "mcg", DailyRule.SUM, MetricGroup.NUTRITION),
    NUTRITION_NIACIN(59, "nutrition_niacin", "Niacin", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryNiacin")),
    NUTRITION_PANTOTHENIC_ACID(60, "nutrition_pantothenic_acid", "Pantothenic acid", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryPantothenicAcid")),
    NUTRITION_RIBOFLAVIN(61, "nutrition_riboflavin", "Riboflavin", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryRiboflavin")),
    NUTRITION_THIAMIN(62, "nutrition_thiamin", "Thiamin", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryThiamin")),
    NUTRITION_CALCIUM(63, "nutrition_calcium", "Calcium", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryCalcium")),
    NUTRITION_CHLORIDE(64, "nutrition_chloride", "Chloride", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryChloride")),
    NUTRITION_CHROMIUM(65, "nutrition_chromium", "Chromium", "mcg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryChromium")),
    NUTRITION_COPPER(66, "nutrition_copper", "Copper", "mcg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryCopper")),
    NUTRITION_IODINE(67, "nutrition_iodine", "Iodine", "mcg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryIodine")),
    NUTRITION_IRON(68, "nutrition_iron", "Iron", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryIron")),
    NUTRITION_MAGNESIUM(69, "nutrition_magnesium", "Magnesium", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryMagnesium")),
    NUTRITION_MANGANESE(70, "nutrition_manganese", "Manganese", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryManganese")),
    NUTRITION_MOLYBDENUM(71, "nutrition_molybdenum", "Molybdenum", "mcg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryMolybdenum")),
    NUTRITION_PHOSPHORUS(72, "nutrition_phosphorus", "Phosphorus", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryPhosphorus")),
    NUTRITION_POTASSIUM(73, "nutrition_potassium", "Potassium", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryPotassium")),
    NUTRITION_SELENIUM(74, "nutrition_selenium", "Selenium", "mcg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietarySelenium")),
    NUTRITION_SODIUM(75, "nutrition_sodium", "Sodium", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietarySodium")),
    NUTRITION_ZINC(76, "nutrition_zinc", "Zinc", "mg", DailyRule.SUM, MetricGroup.NUTRITION, apple = setOf("HKQuantityTypeIdentifierDietaryZinc")),
    MINDFULNESS(77, "mindfulness", "Mindfulness", null, DailyRule.DURATION, MetricGroup.OTHER, mapOf("unknown" to 0, "meditation" to 1, "breathing" to 2, "music" to 3, "movement" to 4, "unguided" to 5), apple = setOf("HKCategoryTypeIdentifierMindfulSession")),
    MENSTRUATION_FLOW(78, "menstruation_flow", "Menstrual flow", null, DailyRule.MAX, MetricGroup.CYCLE, mapOf("unknown" to 0, "light" to 1, "medium" to 2, "heavy" to 3), apple = setOf("HKCategoryTypeIdentifierMenstrualFlow")),
    INTERMENSTRUAL_BLEEDING(79, "intermenstrual_bleeding", "Bleeding between periods", null, DailyRule.MAX, MetricGroup.CYCLE, mapOf("present" to 1), apple = setOf("HKCategoryTypeIdentifierIntermenstrualBleeding")),
    CERVICAL_MUCUS(80, "cervical_mucus", "Cervical mucus", null, DailyRule.LAST, MetricGroup.CYCLE, mapOf("unknown" to 0, "dry" to 1, "sticky" to 2, "creamy" to 3, "watery" to 4, "egg_white" to 5, "unusual" to 6), apple = setOf("HKCategoryTypeIdentifierCervicalMucusQuality")),
    OVULATION_TEST(81, "ovulation_test", "Ovulation test", null, DailyRule.LAST, MetricGroup.CYCLE, mapOf("inconclusive" to 0, "positive" to 1, "high" to 2, "negative" to 3), apple = setOf("HKCategoryTypeIdentifierOvulationTestResult")),
    SEXUAL_ACTIVITY(82, "sexual_activity", "Sexual activity", null, DailyRule.NONE, MetricGroup.CYCLE, mapOf("unknown" to 0, "protected" to 1, "unprotected" to 2), apple = setOf("HKCategoryTypeIdentifierSexualActivity")),
}

/**
 * One value a record has. [unit] is what a phone sends; times [scale] it is in
 * the unit of [metric].
 */
data class Field(val name: String, val metric: Metric, val unit: String?, val scale: Double = 1.0)

/** The types of Health Connect, with its own names. */
enum class RecordType(
    val wire: String,
    /** The end of Android's permission: `READ_` and this. */
    val permission: String,
    val shape: RecordShape,
    val fields: List<Field>,
) {
    STEPS("StepsRecord", "STEPS", RecordShape.INTERVAL, listOf(
            Field("count", Metric.STEPS, "count"),
        )),
    DISTANCE("DistanceRecord", "DISTANCE", RecordShape.INTERVAL, listOf(
            Field("distance", Metric.DISTANCE, "m"),
        )),
    ELEVATION_GAINED("ElevationGainedRecord", "ELEVATION_GAINED", RecordShape.INTERVAL, listOf(
            Field("elevation", Metric.ELEVATION_GAINED, "m"),
        )),
    FLOORS_CLIMBED("FloorsClimbedRecord", "FLOORS_CLIMBED", RecordShape.INTERVAL, listOf(
            Field("floors", Metric.FLOORS_CLIMBED, "count"),
        )),
    WHEELCHAIR_PUSHES("WheelchairPushesRecord", "WHEELCHAIR_PUSHES", RecordShape.INTERVAL, listOf(
            Field("count", Metric.WHEELCHAIR_PUSHES, "count"),
        )),
    ACTIVE_CALORIES_BURNED("ActiveCaloriesBurnedRecord", "ACTIVE_CALORIES_BURNED", RecordShape.INTERVAL, listOf(
            Field("energy", Metric.ACTIVE_ENERGY, "kcal"),
        )),
    TOTAL_CALORIES_BURNED("TotalCaloriesBurnedRecord", "TOTAL_CALORIES_BURNED", RecordShape.INTERVAL, listOf(
            Field("energy", Metric.TOTAL_ENERGY, "kcal"),
        )),
    STEPS_CADENCE("StepsCadenceRecord", "STEPS", RecordShape.SERIES, listOf(
            Field("rate", Metric.STEP_CADENCE, "count/min"),
        )),
    SPEED("SpeedRecord", "SPEED", RecordShape.SERIES, listOf(
            Field("speed", Metric.SPEED, "m/s"),
        )),
    POWER("PowerRecord", "POWER", RecordShape.SERIES, listOf(
            Field("power", Metric.POWER, "W"),
        )),
    CYCLING_PEDALING_CADENCE("CyclingPedalingCadenceRecord", "EXERCISE", RecordShape.SERIES, listOf(
            Field("revolutionsPerMinute", Metric.CYCLING_CADENCE, "count/min"),
        )),
    VO2_MAX("Vo2MaxRecord", "VO2_MAX", RecordShape.INSTANT, listOf(
            Field("vo2MillilitersPerMinuteKilogram", Metric.VO2_MAX, "ml/kg*min"),
        )),
    ACTIVITY_INTENSITY("ActivityIntensityRecord", "ACTIVITY_INTENSITY", RecordShape.INTERVAL, listOf(
            Field("activityIntensityType", Metric.ACTIVITY_INTENSITY, null),
        )),
    WORKOUT("ExerciseSessionRecord", "EXERCISE", RecordShape.SESSION, emptyList()),
    WEIGHT("WeightRecord", "WEIGHT", RecordShape.INSTANT, listOf(
            Field("weight", Metric.WEIGHT, "kg"),
        )),
    HEIGHT("HeightRecord", "HEIGHT", RecordShape.INSTANT, listOf(
            Field("height", Metric.HEIGHT, "m"),
        )),
    BODY_FAT("BodyFatRecord", "BODY_FAT", RecordShape.INSTANT, listOf(
            Field("percentage", Metric.BODY_FAT, "percent", 0.01),
        )),
    LEAN_BODY_MASS("LeanBodyMassRecord", "LEAN_BODY_MASS", RecordShape.INSTANT, listOf(
            Field("mass", Metric.LEAN_BODY_MASS, "kg"),
        )),
    BONE_MASS("BoneMassRecord", "BONE_MASS", RecordShape.INSTANT, listOf(
            Field("mass", Metric.BONE_MASS, "kg"),
        )),
    BODY_WATER_MASS("BodyWaterMassRecord", "BODY_WATER_MASS", RecordShape.INSTANT, listOf(
            Field("mass", Metric.BODY_WATER_MASS, "kg"),
        )),
    BASAL_METABOLIC_RATE("BasalMetabolicRateRecord", "BASAL_METABOLIC_RATE", RecordShape.INSTANT, listOf(
            Field("basalMetabolicRate", Metric.BASAL_METABOLIC_RATE, "kcal/day"),
        )),
    HEART_RATE("HeartRateRecord", "HEART_RATE", RecordShape.SERIES, listOf(
            Field("beatsPerMinute", Metric.HEART_RATE, "count/min"),
        )),
    RESTING_HEART_RATE("RestingHeartRateRecord", "RESTING_HEART_RATE", RecordShape.INSTANT, listOf(
            Field("beatsPerMinute", Metric.RESTING_HEART_RATE, "count/min"),
        )),
    HEART_RATE_VARIABILITY_RMSSD("HeartRateVariabilityRmssdRecord", "HEART_RATE_VARIABILITY", RecordShape.INSTANT, listOf(
            Field("heartRateVariabilityMillis", Metric.HRV_RMSSD, "ms"),
        )),
    OXYGEN_SATURATION("OxygenSaturationRecord", "OXYGEN_SATURATION", RecordShape.INSTANT, listOf(
            Field("percentage", Metric.OXYGEN_SATURATION, "percent", 0.01),
        )),
    RESPIRATORY_RATE("RespiratoryRateRecord", "RESPIRATORY_RATE", RecordShape.INSTANT, listOf(
            Field("rate", Metric.RESPIRATORY_RATE, "count/min"),
        )),
    BLOOD_PRESSURE("BloodPressureRecord", "BLOOD_PRESSURE", RecordShape.INSTANT, listOf(
            Field("systolic", Metric.BLOOD_PRESSURE_SYSTOLIC, "mmHg"),
            Field("diastolic", Metric.BLOOD_PRESSURE_DIASTOLIC, "mmHg"),
        )),
    BLOOD_GLUCOSE("BloodGlucoseRecord", "BLOOD_GLUCOSE", RecordShape.INSTANT, listOf(
            Field("level", Metric.BLOOD_GLUCOSE, "mmol/L", 18.01559),
        )),
    BODY_TEMPERATURE("BodyTemperatureRecord", "BODY_TEMPERATURE", RecordShape.INSTANT, listOf(
            Field("temperature", Metric.BODY_TEMPERATURE, "degC"),
        )),
    BASAL_BODY_TEMPERATURE("BasalBodyTemperatureRecord", "BASAL_BODY_TEMPERATURE", RecordShape.INSTANT, listOf(
            Field("temperature", Metric.BASAL_BODY_TEMPERATURE, "degC"),
        )),
    SKIN_TEMPERATURE("SkinTemperatureRecord", "SKIN_TEMPERATURE", RecordShape.SERIES, listOf(
            Field("baseline", Metric.SKIN_TEMPERATURE_BASELINE, "degC"),
            Field("delta", Metric.SKIN_TEMPERATURE_DELTA, "degC"),
        )),
    SLEEP_SESSION("SleepSessionRecord", "SLEEP", RecordShape.SESSION, listOf(
            Field("stage", Metric.SLEEP_STAGE, null),
        )),
    HYDRATION("HydrationRecord", "HYDRATION", RecordShape.INTERVAL, listOf(
            Field("volume", Metric.HYDRATION, "mL"),
        )),
    NUTRITION("NutritionRecord", "NUTRITION", RecordShape.INTERVAL, listOf(
            Field("energy", Metric.NUTRITION_ENERGY, "kcal"),
            Field("energyFromFat", Metric.NUTRITION_ENERGY_FROM_FAT, "kcal"),
            Field("totalCarbohydrate", Metric.NUTRITION_TOTAL_CARBOHYDRATE, "g"),
            Field("sugar", Metric.NUTRITION_SUGAR, "g"),
            Field("dietaryFiber", Metric.NUTRITION_DIETARY_FIBER, "g"),
            Field("protein", Metric.NUTRITION_PROTEIN, "g"),
            Field("totalFat", Metric.NUTRITION_TOTAL_FAT, "g"),
            Field("saturatedFat", Metric.NUTRITION_SATURATED_FAT, "g"),
            Field("unsaturatedFat", Metric.NUTRITION_UNSATURATED_FAT, "g"),
            Field("monounsaturatedFat", Metric.NUTRITION_MONOUNSATURATED_FAT, "g"),
            Field("polyunsaturatedFat", Metric.NUTRITION_POLYUNSATURATED_FAT, "g"),
            Field("transFat", Metric.NUTRITION_TRANS_FAT, "g"),
            Field("cholesterol", Metric.NUTRITION_CHOLESTEROL, "mg"),
            Field("caffeine", Metric.NUTRITION_CAFFEINE, "mg"),
            Field("vitaminA", Metric.NUTRITION_VITAMIN_A, "mcg"),
            Field("vitaminB6", Metric.NUTRITION_VITAMIN_B6, "mg"),
            Field("vitaminB12", Metric.NUTRITION_VITAMIN_B12, "mcg"),
            Field("vitaminC", Metric.NUTRITION_VITAMIN_C, "mg"),
            Field("vitaminD", Metric.NUTRITION_VITAMIN_D, "mcg"),
            Field("vitaminE", Metric.NUTRITION_VITAMIN_E, "mg"),
            Field("vitaminK", Metric.NUTRITION_VITAMIN_K, "mcg"),
            Field("biotin", Metric.NUTRITION_BIOTIN, "mcg"),
            Field("folate", Metric.NUTRITION_FOLATE, "mcg"),
            Field("folicAcid", Metric.NUTRITION_FOLIC_ACID, "mcg"),
            Field("niacin", Metric.NUTRITION_NIACIN, "mg"),
            Field("pantothenicAcid", Metric.NUTRITION_PANTOTHENIC_ACID, "mg"),
            Field("riboflavin", Metric.NUTRITION_RIBOFLAVIN, "mg"),
            Field("thiamin", Metric.NUTRITION_THIAMIN, "mg"),
            Field("calcium", Metric.NUTRITION_CALCIUM, "mg"),
            Field("chloride", Metric.NUTRITION_CHLORIDE, "mg"),
            Field("chromium", Metric.NUTRITION_CHROMIUM, "mcg"),
            Field("copper", Metric.NUTRITION_COPPER, "mcg"),
            Field("iodine", Metric.NUTRITION_IODINE, "mcg"),
            Field("iron", Metric.NUTRITION_IRON, "mg"),
            Field("magnesium", Metric.NUTRITION_MAGNESIUM, "mg"),
            Field("manganese", Metric.NUTRITION_MANGANESE, "mg"),
            Field("molybdenum", Metric.NUTRITION_MOLYBDENUM, "mcg"),
            Field("phosphorus", Metric.NUTRITION_PHOSPHORUS, "mg"),
            Field("potassium", Metric.NUTRITION_POTASSIUM, "mg"),
            Field("selenium", Metric.NUTRITION_SELENIUM, "mcg"),
            Field("sodium", Metric.NUTRITION_SODIUM, "mg"),
            Field("zinc", Metric.NUTRITION_ZINC, "mg"),
        )),
    MINDFULNESS_SESSION("MindfulnessSessionRecord", "MINDFULNESS", RecordShape.SESSION, listOf(
            Field("mindfulnessSessionType", Metric.MINDFULNESS, null),
        )),
    MENSTRUATION_FLOW("MenstruationFlowRecord", "MENSTRUATION", RecordShape.INSTANT, listOf(
            Field("flow", Metric.MENSTRUATION_FLOW, null),
        )),
    INTERMENSTRUAL_BLEEDING("IntermenstrualBleedingRecord", "INTERMENSTRUAL_BLEEDING", RecordShape.INSTANT, listOf(
            Field("presence", Metric.INTERMENSTRUAL_BLEEDING, null),
        )),
    CERVICAL_MUCUS("CervicalMucusRecord", "CERVICAL_MUCUS", RecordShape.INSTANT, listOf(
            Field("appearance", Metric.CERVICAL_MUCUS, null),
        )),
    OVULATION_TEST("OvulationTestRecord", "OVULATION_TEST", RecordShape.INSTANT, listOf(
            Field("result", Metric.OVULATION_TEST, null),
        )),
    SEXUAL_ACTIVITY("SexualActivityRecord", "SEXUAL_ACTIVITY", RecordShape.INSTANT, listOf(
            Field("protectionUsed", Metric.SEXUAL_ACTIVITY, null),
        )),
    MENSTRUATION_PERIOD("MenstruationPeriodRecord", "MENSTRUATION", RecordShape.SESSION, emptyList()),
    PLANNED_EXERCISE_SESSION("PlannedExerciseSessionRecord", "PLANNED_EXERCISE", RecordShape.SESSION, emptyList()),
    ;

    companion object {
        private val byWire = entries.associateBy { it.wire }

        fun named(wire: String): RecordType? = byWire[wire]
    }
}

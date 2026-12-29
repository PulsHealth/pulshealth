import PulsHealthSync

/// What each catalog type is, in a sentence or two, as its Explore page says
/// it under the title. Written for the person whose data it is: what the
/// number means and where it comes from, never advice or a normal range (the
/// articles on the site hold those, with their sources). The words are our
/// own, not Apple's.
///
/// `TypeDescriptionTests` fails when a catalog type has none.
enum TypeDescriptions {
    static func text(for identifier: String) -> String? {
        all[identifier].map { HealthTypeText.text(.desc, identifier, english: $0) }
    }

    /// In English; `text(for:)` is what a screen shows.
    static let all: [String: String] = [
        // Activity
        "HKActivitySummaryTypeIdentifier":
            "Your Move, Exercise and Stand rings for each day, with the goals you had set.",
        "HKQuantityTypeIdentifierStepCount":
            "The steps you take, counted by your iPhone when you carry it and your Apple Watch when you wear it.",
        "HKQuantityTypeIdentifierDistanceWalkingRunning":
            "How far you walk and run, estimated from your movement and, outdoors, your location.",
        "HKQuantityTypeIdentifierDistanceCycling":
            "How far you ride, usually recorded during cycling workouts.",
        "HKQuantityTypeIdentifierDistanceSwimming":
            "How far you swim. In a pool it is worked out from your lengths and the pool size you set.",
        "HKQuantityTypeIdentifierSwimmingStrokeCount":
            "The arm strokes counted while you swim.",
        "HKQuantityTypeIdentifierFlightsClimbed":
            "The flights of stairs you climb. One flight is a rise of about 10 feet (3 meters).",
        "HKQuantityTypeIdentifierActiveEnergyBurned":
            "An estimate of the energy you burn by moving, on top of what your body uses at rest. It fills the Move ring.",
        "HKQuantityTypeIdentifierBasalEnergyBurned":
            "An estimate of the energy your body uses just to keep going, before any activity is added.",
        "HKQuantityTypeIdentifierAppleExerciseTime":
            "Minutes of movement at the effort of a brisk walk or harder. They fill the Exercise ring.",
        "HKQuantityTypeIdentifierAppleMoveTime":
            "Minutes of active, full-body movement. They fill the Move ring when it is set to count minutes instead of energy.",
        "HKQuantityTypeIdentifierAppleStandTime":
            "The minutes you spend standing. The Stand ring counts something else: hours in which you stood and moved.",
        "HKCategoryTypeIdentifierAppleStandHour":
            "Whether you stood and moved for at least a minute in each hour. These hours fill the Stand ring.",
        "HKQuantityTypeIdentifierPhysicalEffort":
            "An estimate of how hard your body is working, in METs. One MET is about what you use sitting still.",
        "HKQuantityTypeIdentifierTimeInDaylight":
            "The minutes you spend in daylight, estimated by the light sensor in your Apple Watch.",
        "HKQuantityTypeIdentifierUVExposure":
            "The UV index recorded around you, which says how strong the sun’s ultraviolet light is.",
        "HKWorkoutTypeIdentifier":
            "The workouts you record, with their activity, duration, distance and energy.",

        // Running, cycling and walking form
        "HKQuantityTypeIdentifierRunningSpeed":
            "How fast you run, recorded throughout a running workout.",
        "HKQuantityTypeIdentifierRunningPower":
            "An estimate of the work you put into running, in watts. It rises with speed and on hills.",
        "HKQuantityTypeIdentifierRunningStrideLength":
            "The distance you cover with each step while running.",
        "HKQuantityTypeIdentifierRunningVerticalOscillation":
            "How far your body moves up and down with each step while running.",
        "HKQuantityTypeIdentifierRunningGroundContactTime":
            "How long each foot stays on the ground while running, in milliseconds.",
        "HKQuantityTypeIdentifierCyclingSpeed":
            "How fast you ride, recorded throughout a cycling workout.",
        "HKQuantityTypeIdentifierCyclingPower":
            "How hard you push the pedals, in watts, measured by a power meter.",
        "HKQuantityTypeIdentifierCyclingCadence":
            "How fast you turn the pedals, in revolutions per minute.",
        "HKQuantityTypeIdentifierWalkingSpeed":
            "How fast you walk on flat ground, estimated by your iPhone when you carry it near your waist.",
        "HKQuantityTypeIdentifierWalkingStepLength":
            "The distance between your front and back foot when you walk on flat ground.",
        "HKQuantityTypeIdentifierWalkingAsymmetryPercentage":
            "The share of your steps in which one foot moves faster or slower than the other. An even walk is close to zero.",
        "HKQuantityTypeIdentifierWalkingDoubleSupportPercentage":
            "The share of your walk in which both feet are on the ground at once. It is linked to balance.",
        "HKQuantityTypeIdentifierNumberOfTimesFallen":
            "Falls that were detected by a device or added by you.",

        // Heart
        "HKQuantityTypeIdentifierHeartRate":
            "How many times your heart beats per minute. Apple Watch checks it through the day and far more often during workouts.",
        "HKQuantityTypeIdentifierRestingHeartRate":
            "Your heart rate when you are awake, calm and still. Apple Watch estimates it from readings across the day.",
        "HKQuantityTypeIdentifierWalkingHeartRateAverage":
            "Your average heart rate while walking at a steady pace, estimated by Apple Watch through the day.",
        "HKQuantityTypeIdentifierHeartRateVariabilitySDNN":
            "How much the time between your heartbeats varies, in milliseconds. SDNN looks at the spread over a short recording.",
        "HKQuantityTypeIdentifierHeartRateVariabilityRMSSD":
            "How much the time between your heartbeats varies, in milliseconds. RMSSD looks at the change from one beat to the next.",
        "HKQuantityTypeIdentifierHeartRateRecoveryOneMinute":
            "How many beats per minute your heart rate drops in the first minute after exercise.",
        "HKQuantityTypeIdentifierVO2Max":
            "An estimate of the most oxygen your body can use during hard exercise. It is a common measure of cardio fitness.",
        "HKQuantityTypeIdentifierAtrialFibrillationBurden":
            "An estimate of how much of the time your heart showed signs of atrial fibrillation, an irregular rhythm.",
        "HKQuantityTypeIdentifierPeripheralPerfusionIndex":
            "How strong your pulse is where a sensor measures it, such as a fingertip.",
        "HKDataTypeIdentifierElectrocardiogram":
            "Recordings of the electrical signals that make your heart beat, taken with the ECG app on Apple Watch.",
        "HKDataTypeIdentifierHeartbeatSeries":
            "The exact timing of each heartbeat in a short recording. Heart rate variability is worked out from it.",
        "HKCategoryTypeIdentifierHighHeartRateEvent":
            "Notifications that your heart rate was above the limit you set while you seemed to be inactive.",
        "HKCategoryTypeIdentifierLowHeartRateEvent":
            "Notifications that your heart rate was below the limit you set while you seemed to be inactive.",
        "HKCategoryTypeIdentifierIrregularHeartRhythmEvent":
            "Notifications that Apple Watch saw an irregular rhythm that may be atrial fibrillation.",
        "HKCategoryTypeIdentifierLowCardioFitnessEvent":
            "Notifications that your estimated cardio fitness has stayed in the low range for your age and sex.",

        // Vital signs
        "HKQuantityTypeIdentifierBloodPressureSystolic":
            "The upper number of a blood pressure reading: the pressure in your arteries as your heart beats.",
        "HKQuantityTypeIdentifierBloodPressureDiastolic":
            "The lower number of a blood pressure reading: the pressure in your arteries between heartbeats.",
        "HKQuantityTypeIdentifierOxygenSaturation":
            "The share of your red blood cells’ hemoglobin that is carrying oxygen.",
        "HKQuantityTypeIdentifierRespiratoryRate":
            "How many breaths you take per minute. Apple Watch estimates it while you sleep.",
        "HKQuantityTypeIdentifierBodyTemperature":
            "Your body temperature, from a thermometer or added by hand. Where it is measured changes the number.",
        "HKQuantityTypeIdentifierBasalBodyTemperature":
            "Your temperature at rest, taken as soon as you wake up. It is often used to follow a menstrual cycle.",
        "HKQuantityTypeIdentifierAppleSleepingWristTemperature":
            "The temperature of your wrist while you sleep, measured by Apple Watch. It is not the same as body temperature.",
        "HKQuantityTypeIdentifierBloodGlucose":
            "The amount of sugar in your blood, from a glucose monitor, a finger-prick test or added by hand.",
        "HKQuantityTypeIdentifierBloodAlcoholContent":
            "The share of alcohol in your blood, from a connected breathalyzer or added by hand.",

        // Body measurements
        "HKQuantityTypeIdentifierBodyMass":
            "Your weight, from a connected scale or added by hand.",
        "HKQuantityTypeIdentifierBodyMassIndex":
            "Your weight compared with your height. It does not tell muscle from fat.",
        "HKQuantityTypeIdentifierBodyFatPercentage":
            "The share of your weight that is fat, usually estimated by a smart scale.",
        "HKQuantityTypeIdentifierLeanBodyMass":
            "Your weight without the fat: muscle, bone, organs and water.",
        "HKQuantityTypeIdentifierHeight":
            "How tall you are, as you or an app recorded it.",
        "HKQuantityTypeIdentifierWaistCircumference":
            "The distance around your waist, usually measured with a tape and added by hand.",

        // Sleep and mind
        "HKCategoryTypeIdentifierSleepAnalysis":
            "When you were in bed, awake or asleep, and your time in core, deep and REM sleep when a device tracks stages.",
        "HKCategoryTypeIdentifierSleepApneaEvent":
            "Notifications that Apple Watch saw repeated breathing disturbances in your sleep that may be sleep apnea.",
        "HKCategoryTypeIdentifierMindfulSession":
            "Time you spend on mindfulness, such as breathing exercises and meditation, recorded by apps.",
        "HKDataTypeIdentifierStateOfMind":
            "The emotions and moods you log, how pleasant they felt, and what you linked them to.",

        // Hearing
        "HKQuantityTypeIdentifierEnvironmentalAudioExposure":
            "How loud the sound around you is, in decibels, measured by Apple Watch.",
        "HKQuantityTypeIdentifierHeadphoneAudioExposure":
            "How loud the sound in your headphones is, in decibels.",
        "HKQuantityTypeIdentifierEnvironmentalSoundReduction":
            "How much your headphones lower the sound around you, in decibels.",
        "HKCategoryTypeIdentifierAudioExposureEvent":
            "Notifications that the sound around you was loud enough to affect your hearing over time.",
        "HKCategoryTypeIdentifierHeadphoneAudioExposureEvent":
            "Notifications that your headphone listening reached the recommended limit for seven days.",

        // Nutrition
        "HKQuantityTypeIdentifierDietaryEnergyConsumed":
            "The energy in what you eat and drink, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryProtein":
            "The protein in what you eat and drink, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryCarbohydrates":
            "The carbohydrates in what you eat and drink, including sugar, starch and fiber.",
        "HKQuantityTypeIdentifierDietaryFatTotal":
            "All the fat in what you eat and drink, saturated and unsaturated.",
        "HKQuantityTypeIdentifierDietaryFiber":
            "The fiber in what you eat, the part of plants your body does not fully digest.",
        "HKQuantityTypeIdentifierDietarySugar":
            "The sugar in what you eat and drink, as logged by you or your food app. It is part of your carbohydrates.",
        "HKQuantityTypeIdentifierDietarySodium":
            "The sodium in what you eat and drink. Most of it comes from salt.",
        "HKQuantityTypeIdentifierDietaryCaffeine":
            "The caffeine you have from coffee, tea, other drinks, food and supplements.",
        "HKQuantityTypeIdentifierDietaryWater":
            "The water you drink, as logged by you or an app.",

        // Self care
        "HKCategoryTypeIdentifierHandwashingEvent":
            "The times you wash your hands, and for how long, detected by Apple Watch.",
        "HKCategoryTypeIdentifierToothbrushingEvent":
            "The times you brush your teeth, and for how long, usually sent by a connected toothbrush.",

        // Movement, sport and medical measurements
        "HKQuantityTypeIdentifierCyclingFunctionalThresholdPower":
            "The highest power you could hold for about an hour of cycling, estimated by a device or app, in watts.",
        "HKQuantityTypeIdentifierDistanceDownhillSnowSports":
            "How far you go downhill while skiing or snowboarding.",
        "HKQuantityTypeIdentifierDistanceCrossCountrySkiing":
            "How far you go while cross-country skiing.",
        "HKQuantityTypeIdentifierCrossCountrySkiingSpeed":
            "How fast you go while cross-country skiing.",
        "HKQuantityTypeIdentifierDistanceRowing":
            "How far you row, usually recorded during rowing workouts.",
        "HKQuantityTypeIdentifierRowingSpeed":
            "How fast you row, usually recorded during rowing workouts.",
        "HKQuantityTypeIdentifierDistancePaddleSports":
            "How far you paddle, such as in a kayak, in a canoe or on a paddleboard.",
        "HKQuantityTypeIdentifierPaddleSportsSpeed":
            "How fast you go while paddling, such as in a kayak, in a canoe or on a paddleboard.",
        "HKQuantityTypeIdentifierDistanceSkatingSports":
            "How far you skate, on ice or on wheels.",
        "HKQuantityTypeIdentifierDistanceWheelchair":
            "How far you travel by pushing a wheelchair, estimated by Apple Watch when it is set for wheelchair use.",
        "HKQuantityTypeIdentifierPushCount":
            "The wheelchair pushes you make, counted by Apple Watch when it is set for wheelchair use.",
        "HKQuantityTypeIdentifierUnderwaterDepth":
            "How deep you are under water, recorded by an Apple Watch with a depth sensor or by a dive computer.",
        "HKQuantityTypeIdentifierWaterTemperature":
            "The temperature of the water around you while you swim or dive.",
        "HKQuantityTypeIdentifierAppleWalkingSteadiness":
            "An estimate of how steady you are when you walk, from the way your iPhone moves with you.",
        "HKQuantityTypeIdentifierSixMinuteWalkTestDistance":
            "An estimate of how far you could walk in six minutes on flat ground.",
        "HKQuantityTypeIdentifierStairAscentSpeed":
            "How fast you gain height when you walk up stairs.",
        "HKQuantityTypeIdentifierStairDescentSpeed":
            "How fast you lose height when you walk down stairs.",
        "HKQuantityTypeIdentifierHipCircumference":
            "The distance around your hips, usually measured with a tape and added by hand.",
        "HKQuantityTypeIdentifierAppleSleepingBreathingDisturbances":
            "An estimate of how often your breathing was interrupted while you slept, from the movement of Apple Watch.",
        "HKQuantityTypeIdentifierForcedVitalCapacity":
            "All the air you can breathe out with force after one deep breath, measured with a spirometer.",
        "HKQuantityTypeIdentifierForcedExpiratoryVolume1":
            "The air you can breathe out with force in the first second after a deep breath, measured with a spirometer.",
        "HKQuantityTypeIdentifierPeakExpiratoryFlowRate":
            "The fastest you can blow air out after a deep breath, measured with a peak flow meter.",
        "HKQuantityTypeIdentifierInhalerUsage":
            "The puffs you take from an inhaler, from a connected inhaler or added by hand.",
        "HKQuantityTypeIdentifierInsulinDelivery":
            "The insulin you take, from a pump, a connected pen or added by hand.",
        "HKQuantityTypeIdentifierElectrodermalActivity":
            "How well your skin conducts electricity. It rises as you sweat, even a little.",
        "HKCategoryTypeIdentifierHypertensionEvent":
            "Notifications that Apple Watch saw signs of high blood pressure over several weeks. It does not measure your blood pressure.",
        "HKCategoryTypeIdentifierAppleWalkingSteadinessEvent":
            "Notifications that your walking steadiness was low or very low.",

        // Vitamins, minerals and other nutrition
        "HKQuantityTypeIdentifierNumberOfAlcoholicBeverages":
            "The alcoholic drinks you have, counted as standard drinks and logged by you or an app.",
        "HKQuantityTypeIdentifierDietaryFatSaturated":
            "The saturated fat in what you eat and drink, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryFatMonounsaturated":
            "The monounsaturated fat in what you eat, found in foods such as olive oil, nuts and avocado.",
        "HKQuantityTypeIdentifierDietaryFatPolyunsaturated":
            "The polyunsaturated fat in what you eat, found in foods such as fish, seeds and walnuts.",
        "HKQuantityTypeIdentifierDietaryCholesterol":
            "The cholesterol in what you eat. It is not the cholesterol measured in a blood test.",
        "HKQuantityTypeIdentifierDietaryVitaminA":
            "The vitamin A in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryThiamin":
            "The thiamin, or vitamin B1, in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryRiboflavin":
            "The riboflavin, or vitamin B2, in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryNiacin":
            "The niacin, or vitamin B3, in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryPantothenicAcid":
            "The pantothenic acid, or vitamin B5, in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryVitaminB6":
            "The vitamin B6 in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryBiotin":
            "The biotin, or vitamin B7, in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryFolate":
            "The folate, or vitamin B9, in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryVitaminB12":
            "The vitamin B12 in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryVitaminC":
            "The vitamin C in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryVitaminD":
            "The vitamin D in what you eat and in supplements. It does not count what your skin makes in sunlight.",
        "HKQuantityTypeIdentifierDietaryVitaminE":
            "The vitamin E in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryVitaminK":
            "The vitamin K in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryCalcium":
            "The calcium in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryChloride":
            "The chloride in what you eat and drink. Most of it comes from salt.",
        "HKQuantityTypeIdentifierDietaryChromium":
            "The chromium in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryCopper":
            "The copper in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryIodine":
            "The iodine in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryIron":
            "The iron in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryMagnesium":
            "The magnesium in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryManganese":
            "The manganese in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryMolybdenum":
            "The molybdenum in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryPhosphorus":
            "The phosphorus in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryPotassium":
            "The potassium in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietarySelenium":
            "The selenium in what you eat and in supplements, as logged by you or your food app.",
        "HKQuantityTypeIdentifierDietaryZinc":
            "The zinc in what you eat and in supplements, as logged by you or your food app.",

        // Symptoms
        "HKCategoryTypeIdentifierAbdominalCramps":
            "Cramps in your belly that you logged, and how strong they were.",
        "HKCategoryTypeIdentifierAcne":
            "Acne that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierAppetiteChanges":
            "Changes in your appetite that you logged, and whether it went up or down.",
        "HKCategoryTypeIdentifierBladderIncontinence":
            "Times you logged leaking urine without meaning to, and how strong it was.",
        "HKCategoryTypeIdentifierBloating":
            "Bloating that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierBreastPain":
            "Breast pain that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierChestTightnessOrPain":
            "Tightness or pain in your chest that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierChills":
            "Chills that you logged, and how strong they were.",
        "HKCategoryTypeIdentifierConstipation":
            "Constipation that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierCoughing":
            "Coughing that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierDiarrhea":
            "Diarrhea that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierDizziness":
            "Dizziness that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierDrySkin":
            "Dry skin that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierFainting":
            "Times you logged that you fainted, and how strong it was.",
        "HKCategoryTypeIdentifierFatigue":
            "Tiredness that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierFever":
            "Fevers that you logged, and how strong they were. The temperature itself is under Body Temperature.",
        "HKCategoryTypeIdentifierGeneralizedBodyAche":
            "Aches across your body that you logged, and how strong they were.",
        "HKCategoryTypeIdentifierHairLoss":
            "Hair loss that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierHeadache":
            "Headaches that you logged, and how strong they were.",
        "HKCategoryTypeIdentifierHeartburn":
            "Heartburn that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierHotFlashes":
            "Hot flashes that you logged, and how strong they were.",
        "HKCategoryTypeIdentifierLossOfSmell":
            "Times you logged that you could not smell as usual, and how strong it was.",
        "HKCategoryTypeIdentifierLossOfTaste":
            "Times you logged that you could not taste as usual, and how strong it was.",
        "HKCategoryTypeIdentifierLowerBackPain":
            "Pain in your lower back that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierMemoryLapse":
            "Lapses of memory that you logged, and how strong they were.",
        "HKCategoryTypeIdentifierMoodChanges":
            "Changes in your mood that you logged. State of Mind holds the moods themselves.",
        "HKCategoryTypeIdentifierNausea":
            "Nausea that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierNightSweats":
            "Sweating at night that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierPelvicPain":
            "Pain in your pelvis that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierRapidPoundingOrFlutteringHeartbeat":
            "Times you logged a heartbeat that felt fast, pounding or fluttering, and how strong it was.",
        "HKCategoryTypeIdentifierRunnyNose":
            "A runny nose that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierShortnessOfBreath":
            "Times you logged being short of breath, and how strong it was.",
        "HKCategoryTypeIdentifierSinusCongestion":
            "Blocked sinuses that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierSkippedHeartbeat":
            "Times you logged that your heart seemed to skip a beat, and how strong it was.",
        "HKCategoryTypeIdentifierSleepChanges":
            "Changes in how you sleep that you logged. Your nights themselves are under Sleep Stages.",
        "HKCategoryTypeIdentifierSoreThroat":
            "Sore throats that you logged, and how strong they were.",
        "HKCategoryTypeIdentifierVaginalDryness":
            "Vaginal dryness that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierVomiting":
            "Vomiting that you logged, and how strong it was.",
        "HKCategoryTypeIdentifierWheezing":
            "Wheezing that you logged, and how strong it was.",

        // Cycle tracking
        "HKCategoryTypeIdentifierMenstrualFlow":
            "The days of your period that you logged, and how heavy the bleeding was.",
        "HKCategoryTypeIdentifierIntermenstrualBleeding":
            "Bleeding between periods that you logged.",
        "HKCategoryTypeIdentifierCervicalMucusQuality":
            "What your cervical mucus was like on the days you logged it. It changes through a menstrual cycle.",
        "HKCategoryTypeIdentifierOvulationTestResult":
            "The results of ovulation tests that you logged or a connected test sent.",
        "HKCategoryTypeIdentifierProgesteroneTestResult":
            "The results of progesterone tests that you logged or a connected test sent.",
        "HKCategoryTypeIdentifierPregnancyTestResult":
            "The results of pregnancy tests that you logged or a connected test sent.",
        "HKCategoryTypeIdentifierSexualActivity":
            "Sexual activity that you logged, and whether protection was used if you noted it.",
        "HKCategoryTypeIdentifierContraceptive":
            "The contraception you logged, its kind and the dates you used it.",
        "HKCategoryTypeIdentifierPregnancy":
            "The dates of a pregnancy that you logged.",
        "HKCategoryTypeIdentifierLactation":
            "The dates you logged for producing breast milk.",
        "HKCategoryTypeIdentifierBleedingDuringPregnancy":
            "Bleeding during a pregnancy that you logged, and how heavy it was.",
        "HKCategoryTypeIdentifierBleedingAfterPregnancy":
            "Bleeding after a pregnancy that you logged, and how heavy it was.",
        "HKCategoryTypeIdentifierIrregularMenstrualCycles":
            "Notices that the cycles you logged varied more in length than expected.",
        "HKCategoryTypeIdentifierInfrequentMenstrualCycles":
            "Notices that the periods you logged were further apart than expected.",
        "HKCategoryTypeIdentifierProlongedMenstrualPeriods":
            "Notices that the periods you logged lasted longer than expected.",
        "HKCategoryTypeIdentifierPersistentIntermenstrualBleeding":
            "Notices that you logged spotting in several of your recent cycles.",
        "HKCategoryTypeIdentifierMenopausalState":
            "The stage of menopause that you logged, and since when.",
        "HKCategoryTypeIdentifierBleedingAfterMenopause":
            "Bleeding after menopause that you logged, and how heavy it was.",
    ]
}

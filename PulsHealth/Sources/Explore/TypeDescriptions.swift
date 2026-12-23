/// What each catalog type is, in a sentence or two, as its Explore page says
/// it under the title. Written for the person whose data it is: what the
/// number means and where it comes from, never advice or a normal range (the
/// articles on the site hold those, with their sources). The words are our
/// own, not Apple's.
///
/// `TypeDescriptionTests` fails when a catalog type has none.
enum TypeDescriptions {
    static func text(for identifier: String) -> String? { all[identifier] }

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
    ]
}

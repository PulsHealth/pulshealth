import SwiftUI
import PulsHealthSync

// Visual identity for catalog types, mirroring Apple Health's category palette.
// UI-only concern, so it lives in the app rather than the library catalog.

extension HealthTypeDescriptor {
    /// The one search over types — Explore, both type pickers and the export
    /// series list: the name, the category or the identifier, ignoring case. The English
    /// name and category are found too, whatever the phone's language.
    func matchesSearch(_ text: String) -> Bool {
        localizedName.localizedCaseInsensitiveContains(text)
            || displayName.localizedCaseInsensitiveContains(text)
            || group.localizedName.localizedCaseInsensitiveContains(text)
            || group.rawValue.localizedCaseInsensitiveContains(text)
            || identifier.localizedCaseInsensitiveContains(text)
    }
}

extension HealthTypeDescriptor.Group {
    /// The order every screen lists the categories in. One the catalog gains
    /// later goes before Other until it is given a place here.
    static let inOrder: [Self] = {
        let first: [Self] = [
            .activity, .body, .heart, .respiratory, .sleep, .workouts, .vitals, .nutrition, .symptoms, .cycle,
        ]
        return first + allCases.filter { !first.contains($0) && $0 != .other } + [.other]
    }()

    var color: Color {
        switch self {
        case .activity: .orange
        case .heart: .red
        case .body: .purple
        case .respiratory: .cyan
        case .sleep: .mint
        case .nutrition: .green
        case .vitals: .pink
        case .symptoms: .blue
        case .cycle: Color(red: 0.80, green: 0.36, blue: 0.66)
        case .workouts: .teal
        case .other: .indigo
        }
    }

    var symbol: String {
        switch self {
        case .activity: "flame.fill"
        case .heart: "heart.fill"
        case .body: "figure.arms.open"
        case .respiratory: "lungs.fill"
        case .sleep: "bed.double.fill"
        case .nutrition: "carrot.fill"
        case .vitals: "waveform.path.ecg"
        case .symptoms: "list.bullet.clipboard.fill"
        case .cycle: "calendar"
        case .workouts: "figure.run"
        case .other: "square.grid.2x2.fill"
        }
    }
}

extension HealthTypeDescriptor {
    var symbol: String { Self.symbolOverrides[identifier] ?? group.symbol }

    private static let symbolOverrides: [String: String] = [
        // Activity
        "HKQuantityTypeIdentifierStepCount": "figure.walk",
        "HKQuantityTypeIdentifierDistanceWalkingRunning": "figure.walk.motion",
        "HKQuantityTypeIdentifierDistanceCycling": "figure.outdoor.cycle",
        "HKQuantityTypeIdentifierFlightsClimbed": "figure.stairs",
        "HKQuantityTypeIdentifierActiveEnergyBurned": "flame.fill",
        "HKQuantityTypeIdentifierBasalEnergyBurned": "flame",
        "HKQuantityTypeIdentifierAppleExerciseTime": "figure.run",
        "HKQuantityTypeIdentifierAppleStandTime": "figure.stand",
        "HKCategoryTypeIdentifierAppleStandHour": "figure.stand",
        "HKQuantityTypeIdentifierWalkingSpeed": "speedometer",
        "HKQuantityTypeIdentifierWalkingStepLength": "ruler",
        "HKQuantityTypeIdentifierWalkingDoubleSupportPercentage": "figure.walk",
        "HKQuantityTypeIdentifierWalkingAsymmetryPercentage": "figure.walk",
        "HKQuantityTypeIdentifierRunningSpeed": "figure.run",
        "HKQuantityTypeIdentifierRunningPower": "bolt.fill",
        "HKQuantityTypeIdentifierRunningGroundContactTime": "figure.run",
        "HKQuantityTypeIdentifierRunningVerticalOscillation": "figure.run",
        "HKQuantityTypeIdentifierRunningStrideLength": "figure.run",
        "HKQuantityTypeIdentifierCyclingPower": "bolt.fill",
        "HKQuantityTypeIdentifierCyclingCadence": "figure.outdoor.cycle",
        "HKQuantityTypeIdentifierCyclingSpeed": "figure.outdoor.cycle",
        "HKQuantityTypeIdentifierDistanceSwimming": "figure.pool.swim",
        "HKQuantityTypeIdentifierSwimmingStrokeCount": "figure.pool.swim",
        "HKQuantityTypeIdentifierVO2Max": "bolt.heart.fill",
        "HKQuantityTypeIdentifierPhysicalEffort": "gauge.medium",

        // Heart
        "HKQuantityTypeIdentifierRestingHeartRate": "arrow.down.heart.fill",
        "HKQuantityTypeIdentifierWalkingHeartRateAverage": "figure.walk",
        "HKQuantityTypeIdentifierHeartRateVariabilitySDNN": "waveform.path",
        "HKQuantityTypeIdentifierHeartRateVariabilityRMSSD": "waveform.path",
        "HKQuantityTypeIdentifierAtrialFibrillationBurden": "waveform.path.ecg.rectangle",
        "HKDataTypeIdentifierHeartbeatSeries": "waveform.path",
        "HKDataTypeIdentifierElectrocardiogram": "waveform.path.ecg",

        // Body
        "HKQuantityTypeIdentifierBodyMass": "scalemass.fill",
        "HKQuantityTypeIdentifierBodyMassIndex": "scalemass",
        "HKQuantityTypeIdentifierLeanBodyMass": "scalemass",
        "HKQuantityTypeIdentifierBodyFatPercentage": "percent",
        "HKQuantityTypeIdentifierHeight": "ruler.fill",
        "HKQuantityTypeIdentifierWaistCircumference": "ruler",
        "HKQuantityTypeIdentifierBodyTemperature": "medical.thermometer.fill",
        "HKQuantityTypeIdentifierBasalBodyTemperature": "medical.thermometer",
        "HKQuantityTypeIdentifierAppleSleepingWristTemperature": "medical.thermometer",

        // Respiratory / vitals
        "HKQuantityTypeIdentifierOxygenSaturation": "drop.fill",
        "HKQuantityTypeIdentifierBloodGlucose": "drop.fill",
        "HKQuantityTypeIdentifierBloodAlcoholContent": "drop",
        "HKQuantityTypeIdentifierNumberOfTimesFallen": "figure.fall",

        // Sleep
        "HKCategoryTypeIdentifierSleepApneaEvent": "zzz",

        // Nutrition
        "HKQuantityTypeIdentifierDietaryEnergyConsumed": "fork.knife",
        "HKQuantityTypeIdentifierDietaryWater": "drop.fill",
        "HKQuantityTypeIdentifierDietaryCaffeine": "cup.and.saucer.fill",

        // Other
        "HKQuantityTypeIdentifierEnvironmentalAudioExposure": "ear.fill",
        "HKQuantityTypeIdentifierHeadphoneAudioExposure": "headphones",
        "HKQuantityTypeIdentifierEnvironmentalSoundReduction": "ear.fill",
        "HKCategoryTypeIdentifierEnvironmentalAudioExposureEvent": "ear.trianglebadge.exclamationmark",
        "HKCategoryTypeIdentifierHeadphoneAudioExposureEvent": "ear.trianglebadge.exclamationmark",
        "HKQuantityTypeIdentifierTimeInDaylight": "sun.max.fill",
        "HKQuantityTypeIdentifierUVExposure": "sun.max.fill",
        "HKCategoryTypeIdentifierMindfulSession": "brain.head.profile",
        "HKCategoryTypeIdentifierHandwashingEvent": "hands.and.sparkles.fill",
        "HKCategoryTypeIdentifierToothbrushingEvent": "mouth.fill",
        "HKDataTypeIdentifierStateOfMind": "face.smiling",

        // Movement, sport and medical measurements; vitamins and minerals
        "HKQuantityTypeIdentifierCyclingFunctionalThresholdPower": "bolt.fill",
        "HKQuantityTypeIdentifierDistanceDownhillSnowSports": "figure.skiing.downhill",
        "HKQuantityTypeIdentifierDistanceCrossCountrySkiing": "figure.skiing.crosscountry",
        "HKQuantityTypeIdentifierCrossCountrySkiingSpeed": "figure.skiing.crosscountry",
        "HKQuantityTypeIdentifierDistanceRowing": "figure.rower",
        "HKQuantityTypeIdentifierRowingSpeed": "figure.rower",
        "HKQuantityTypeIdentifierDistancePaddleSports": "oar.2.crossed",
        "HKQuantityTypeIdentifierPaddleSportsSpeed": "oar.2.crossed",
        "HKQuantityTypeIdentifierDistanceSkatingSports": "figure.skating",
        "HKQuantityTypeIdentifierDistanceWheelchair": "figure.roll",
        "HKQuantityTypeIdentifierPushCount": "figure.roll",
        "HKQuantityTypeIdentifierUnderwaterDepth": "water.waves.and.arrow.down",
        "HKQuantityTypeIdentifierWaterTemperature": "thermometer.medium",
        "HKQuantityTypeIdentifierAppleWalkingSteadiness": "figure.walk.motion",
        "HKQuantityTypeIdentifierSixMinuteWalkTestDistance": "figure.walk",
        "HKQuantityTypeIdentifierStairAscentSpeed": "figure.stairs",
        "HKQuantityTypeIdentifierStairDescentSpeed": "figure.stairs",
        "HKQuantityTypeIdentifierHipCircumference": "ruler",
        "HKQuantityTypeIdentifierAppleSleepingBreathingDisturbances": "lungs.fill",
        "HKQuantityTypeIdentifierInhalerUsage": "inhaler.fill",
        "HKQuantityTypeIdentifierInsulinDelivery": "syringe.fill",
        "HKQuantityTypeIdentifierElectrodermalActivity": "hand.raised.fill",
        "HKQuantityTypeIdentifierNumberOfAlcoholicBeverages": "wineglass.fill",
        "HKQuantityTypeIdentifierDietaryVitaminA": "pills.fill",
        "HKQuantityTypeIdentifierDietaryThiamin": "pills.fill",
        "HKQuantityTypeIdentifierDietaryRiboflavin": "pills.fill",
        "HKQuantityTypeIdentifierDietaryNiacin": "pills.fill",
        "HKQuantityTypeIdentifierDietaryPantothenicAcid": "pills.fill",
        "HKQuantityTypeIdentifierDietaryVitaminB6": "pills.fill",
        "HKQuantityTypeIdentifierDietaryBiotin": "pills.fill",
        "HKQuantityTypeIdentifierDietaryFolate": "pills.fill",
        "HKQuantityTypeIdentifierDietaryVitaminB12": "pills.fill",
        "HKQuantityTypeIdentifierDietaryVitaminC": "pills.fill",
        "HKQuantityTypeIdentifierDietaryVitaminD": "pills.fill",
        "HKQuantityTypeIdentifierDietaryVitaminE": "pills.fill",
        "HKQuantityTypeIdentifierDietaryVitaminK": "pills.fill",
        "HKQuantityTypeIdentifierDietaryCalcium": "pills.fill",
        "HKQuantityTypeIdentifierDietaryChloride": "pills.fill",
        "HKQuantityTypeIdentifierDietaryChromium": "pills.fill",
        "HKQuantityTypeIdentifierDietaryCopper": "pills.fill",
        "HKQuantityTypeIdentifierDietaryIodine": "pills.fill",
        "HKQuantityTypeIdentifierDietaryIron": "pills.fill",
        "HKQuantityTypeIdentifierDietaryMagnesium": "pills.fill",
        "HKQuantityTypeIdentifierDietaryManganese": "pills.fill",
        "HKQuantityTypeIdentifierDietaryMolybdenum": "pills.fill",
        "HKQuantityTypeIdentifierDietaryPhosphorus": "pills.fill",
        "HKQuantityTypeIdentifierDietaryPotassium": "pills.fill",
        "HKQuantityTypeIdentifierDietarySelenium": "pills.fill",
        "HKQuantityTypeIdentifierDietaryZinc": "pills.fill",
        "HKCategoryTypeIdentifierHypertensionEvent": "heart.text.square.fill",
        "HKCategoryTypeIdentifierAppleWalkingSteadinessEvent": "figure.walk.motion",
    ]
}

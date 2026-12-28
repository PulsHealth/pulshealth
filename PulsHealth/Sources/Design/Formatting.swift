import Foundation
import PulsHealthSync

// Formatting helpers shared by views.

extension Int {
    var byteString: String {
        ByteCountFormatter.string(fromByteCount: Int64(self), countStyle: .file)
    }

    var compactString: String {
        if self >= 1_000_000 { return String(format: "%.1fM", Double(self) / 1_000_000) }
        if self >= 10_000 { return String(format: "%.0fK", Double(self) / 1_000) }
        return formatted()
    }
}

extension TimeInterval {
    var shortDuration: String {
        if self < 1 { return String(format: "%.0f ms", self * 1000) }
        if self < 90 { return String(format: "%.1f s", self) }
        if self < 5_400 { return String(format: "%.0f min", self / 60) }
        return String(format: "%.1f h", self / 3600)
    }
}

extension Date {
    var relativeString: String {
        // The formatter puts no time at all in the future: "in 0s".
        if abs(timeIntervalSinceNow) < 1 { return "just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: self, relativeTo: Date())
    }
}

extension HealthTypeDescriptor {
    /// The unit as people say it, for display only: the wire, the exports and
    /// the database keep `unitString`. Nil for a plain count.
    var plainUnit: String? {
        switch unitString {
        case nil, "count": nil
        case "count/min": identifier.contains("HeartRate") ? "bpm" : "per min"
        case "degC": "°C"
        case "dBASPL": "dB"
        case "mcS": "µS"
        case "ml/kg*min": "mL/kg·min"
        // One MET is 1 kcal per kilogram per hour.
        case "kcal/hr*kg": "MET"
        default: unitString
        }
    }

    /// The type's name as the title of its own page. A large title is one line
    /// and cuts off what does not fit an iPhone, so the longest names get a
    /// shorter one; lists, exports and the protocol keep `displayName`.
    var pageTitle: String {
        shortName.map { HealthTypeText.text(.title, identifier, english: $0) } ?? localizedName
    }

    /// In English, the names too long for a title.
    private var shortName: String? {
        switch identifier {
        case "HKDataTypeIdentifierHeartbeatSeries": "Heartbeat Series"
        case "HKQuantityTypeIdentifierDistanceWalkingRunning": "Walk + Run Distance"
        case "HKQuantityTypeIdentifierBloodPressureSystolic": "Systolic Pressure"
        case "HKQuantityTypeIdentifierBloodPressureDiastolic": "Diastolic Pressure"
        case "HKQuantityTypeIdentifierAppleSleepingWristTemperature": "Wrist Temperature"
        case "HKQuantityTypeIdentifierBasalBodyTemperature": "Basal Temperature"
        case "HKCategoryTypeIdentifierLowCardioFitnessEvent": "Low Cardio Fitness"
        case "HKCategoryTypeIdentifierAudioExposureEvent": "Loud Environment"
        case "HKCategoryTypeIdentifierHeadphoneAudioExposureEvent": "Loud Headphones"
        case "HKCategoryTypeIdentifierAppleWalkingSteadinessEvent": "Unsteady Walking"
        case "HKCategoryTypeIdentifierBleedingAfterMenopause": "Menopause Bleeding"
        case "HKCategoryTypeIdentifierBleedingAfterPregnancy": "Postpartum Bleeding"
        case "HKCategoryTypeIdentifierBleedingDuringPregnancy": "Pregnancy Bleeding"
        case "HKCategoryTypeIdentifierCervicalMucusQuality": "Cervical Mucus"
        case "HKCategoryTypeIdentifierChestTightnessOrPain": "Chest Pain"
        case "HKCategoryTypeIdentifierIrregularHeartRhythmEvent": "Irregular Rhythm"
        case "HKCategoryTypeIdentifierProgesteroneTestResult": "Progesterone Test"
        case "HKCategoryTypeIdentifierRapidPoundingOrFlutteringHeartbeat": "Rapid Heartbeat"
        case "HKQuantityTypeIdentifierAppleSleepingBreathingDisturbances": "Breathing in Sleep"
        case "HKQuantityTypeIdentifierCrossCountrySkiingSpeed": "Skiing Speed"
        case "HKQuantityTypeIdentifierCyclingFunctionalThresholdPower": "Threshold Power"
        case "HKQuantityTypeIdentifierDietaryPantothenicAcid": "Vitamin B5"
        case "HKQuantityTypeIdentifierDietaryRiboflavin": "Vitamin B2"
        case "HKQuantityTypeIdentifierDistanceCrossCountrySkiing": "Skiing Distance"
        case "HKQuantityTypeIdentifierDistanceDownhillSnowSports": "Downhill Distance"
        case "HKQuantityTypeIdentifierDistancePaddleSports": "Paddle Distance"
        case "HKQuantityTypeIdentifierElectrodermalActivity": "Skin Conductance"
        case "HKQuantityTypeIdentifierForcedExpiratoryVolume1": "Expiratory Volume"
        case "HKQuantityTypeIdentifierSixMinuteWalkTestDistance": "Six-Minute Walk"
        default: nil
        }
    }

    /// How this phone's region reads the type: miles, pounds and °F in the
    /// United States, kilometers, kilograms and °C elsewhere, as the Health
    /// app does. For the type page only; exports, syncs and aggregates keep
    /// the catalog's unit.
    func displayUnit(for system: Locale.MeasurementSystem = Locale.current.measurementSystem) -> DisplayUnit {
        let us = system == .us
        let miles = us || system == .uk
        let name = identifier.replacingOccurrences(of: "HKQuantityTypeIdentifier", with: "")
        switch (unitString, name) {
        case ("m", "DistanceWalkingRunning"), ("m", "DistanceCycling"), ("m", "DistanceWheelchair"),
             ("m", "DistanceRowing"), ("m", "DistancePaddleSports"), ("m", "DistanceSkatingSports"),
             ("m", "DistanceCrossCountrySkiing"), ("m", "DistanceDownhillSnowSports"):
            return miles ? DisplayUnit(label: "mi", factor: 1 / 1_609.344) : DisplayUnit(label: "km", factor: 0.001)
        case ("m", "DistanceSwimming"):
            return us ? DisplayUnit(label: "yd", factor: 1 / 0.9144) : DisplayUnit(label: "m")
        case ("m", "Height"), ("m", "WaistCircumference"), ("m", "HipCircumference"), ("m", "WalkingStepLength"):
            return us ? DisplayUnit(label: "in", factor: 1 / 0.0254) : DisplayUnit(label: "cm", factor: 100)
        case ("m", "RunningStrideLength"), ("m", "UnderwaterDepth"), ("m", "SixMinuteWalkTestDistance"):
            return us ? DisplayUnit(label: "ft", factor: 1 / 0.3048) : DisplayUnit(label: "m")
        case ("m/s", _):
            return miles ? DisplayUnit(label: "mph", factor: 3_600 / 1_609.344) : DisplayUnit(label: "km/h", factor: 3.6)
        case ("kg", _) where us:
            return DisplayUnit(label: "lb", factor: 1 / 0.45359237)
        case ("degC", _) where us:
            return DisplayUnit(label: "°F", factor: 1.8, offset: 32)
        case ("mL", _) where us:
            return DisplayUnit(label: "fl oz", factor: 1 / 29.5735295625)
        default:
            return DisplayUnit(canonical: unitString, label: plainUnit)
        }
    }
}

/// A unit for the screen and what turns a stored value into it.
struct DisplayUnit: Equatable {
    var label: String?
    var factor = 1.0
    var offset = 0.0

    init(label: String?, factor: Double = 1, offset: Double = 0) {
        self.label = label
        self.factor = factor
        self.offset = offset
    }

    /// The stored unit itself, except that HealthKit's percent is a
    /// fraction: 0.97 is shown as 97.
    init(canonical: String?, label: String?) {
        self.init(label: label, factor: canonical == "%" ? 100 : 1)
    }

    func value(_ stored: Double) -> Double { stored * factor + offset }
}

import Foundation
import PulsHealthSync

// Formatting helpers shared by views.

extension Int {
    var byteString: String {
        // The formatter knows only the iPhone's language, and the style writes "kB".
        guard AppLanguage.choice != nil else { return ByteCountFormatter.string(fromByteCount: Int64(self), countStyle: .file) }
        return AppLanguage.code == "en" ? logByteString : Int64(self).shown(.byteCount(style: .file))
    }

    var compactString: String {
        guard self >= 10_000 else { return shown() }
        // English is the same in all its regions, which write "12k" or "10L".
        if AppLanguage.locale.language.languageCode == .english {
            if self >= 1_000_000 { return String(format: "%.1fM", Double(self) / 1_000_000) }
            return String(format: "%.0fK", Double(self) / 1_000)
        }
        return shown(.number.notation(.compactName).precision(.fractionLength(self >= 1_000_000 ? 1 : 0)))
    }
}

// Numbers for the activity log, in English whatever the phone speaks.

extension Int {
    var logString: String { formatted(.number.locale(Locale(identifier: "en_US"))) }

    /// `byteString`, which has no language to set: "57 KB", "4.2 MB", "1.23 GB".
    var logByteString: String {
        if self == 0 { return "Zero KB" }
        if self < 1_000 { return self == 1 ? "1 byte" : "\(self) bytes" }
        let (divisor, unit, digits) = self < 999_500 ? (1e3, "KB", 0) : self < 999_950_000 ? (1e6, "MB", 1) : (1e9, "GB", 2)
        let number = (Double(self) / divisor)
            .formatted(.number.locale(Locale(identifier: "en_US"))
                .precision(.fractionLength(0...digits)).rounded(rule: .toNearestOrAwayFromZero))
        return "\(number) \(unit)"
    }
}

extension Double {
    /// Exactly this many decimals, no thousands separator, in the phone's digits.
    func fixed(_ decimals: Int = 0) -> String {
        String(format: "%.\(decimals)f", locale: AppLanguage.locale, self)
    }
}

/// A number with its unit of time, as short as a tile or a chart needs it.
enum ShortTime {
    static func milliseconds(_ number: String) -> String {
        String(localized: "\(number) ms", comment: "Milliseconds, short")
    }
    static func seconds(_ number: String) -> String {
        String(localized: "\(number) s", comment: "Seconds, short")
    }
    static func minutes(_ number: String) -> String {
        String(localized: "\(number) min", comment: "Minutes, short")
    }
    static func hours(_ number: String) -> String {
        String(localized: "\(number) h", comment: "Hours, short")
    }
}

extension TimeInterval {
    var shortDuration: String {
        if self < 1 { return ShortTime.milliseconds((self * 1000).fixed()) }
        if self < 90 { return ShortTime.seconds(fixed(1)) }
        if self < 5_400 { return ShortTime.minutes((self / 60).fixed()) }
        return ShortTime.hours((self / 3600).fixed(1))
    }

    /// `shortDuration` in English, for the logs.
    var logDuration: String {
        if self < 1 { return String(format: "%.0f ms", self * 1000) }
        if self < 90 { return String(format: "%.1f s", self) }
        if self < 5_400 { return String(format: "%.0f min", self / 60) }
        return String(format: "%.1f h", self / 3600)
    }
}

extension Date {
    var relativeString: String {
        // The formatter puts no time at all in the future: "in 0s".
        if abs(timeIntervalSinceNow) < 1 { return String(localized: "just now", comment: "When something happened, on its own or after a label") }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = AppLanguage.locale
        // The shortest style is “-30 min” in these two, like a minus.
        let code = AppLanguage.locale.language.languageCode?.identifier
        formatter.unitsStyle = ["fr", "ru"].contains(code) ? .short : .abbreviated
        return formatter.localizedString(for: self, relativeTo: Date())
    }
}

extension HealthTypeDescriptor {
    /// The unit as people say it, for display only: the wire, the exports and
    /// the database keep `unitString`. Nil for a plain count.
    var plainUnit: String? {
        switch unitString {
        case nil, "count": nil
        case "count/min":
            identifier.contains("HeartRate")
                ? String(localized: "bpm", comment: "Unit after a number: heart beats per minute")
                : String(localized: "per min", comment: "Unit after a number: times per minute, such as breaths")
        case "degC": "°C"
        case "dBASPL": String(localized: "dB", comment: "Unit after a number: decibels")
        case "mcS": String(localized: "µS", comment: "Unit after a number: microsiemens")
        case "ml/kg*min": String(localized: "mL/kg·min", comment: "Unit after a number: milliliters per kilogram per minute")
        // One MET is 1 kcal per kilogram per hour.
        case "kcal/hr*kg": String(localized: "MET", comment: "Unit after a number: metabolic equivalent of task")
        case "kcal": String(localized: "kcal", comment: "Unit after a number: kilocalories")
        case "m": String(localized: "m", comment: "Unit after a number: meters")
        case "cm": String(localized: "cm", comment: "Unit after a number: centimeters")
        case "kg": String(localized: "kg", comment: "Unit after a number: kilograms")
        case "g": String(localized: "g", comment: "Unit after a number: grams")
        case "mg": String(localized: "mg", comment: "Unit after a number: milligrams")
        case "mcg": String(localized: "mcg", comment: "Unit after a number: micrograms")
        case "L": String(localized: "L", comment: "Unit after a number: liters")
        case "mL": String(localized: "mL", comment: "Unit after a number: milliliters")
        case "L/min": String(localized: "L/min", comment: "Unit after a number: liters per minute")
        case "mg/dL": String(localized: "mg/dL", comment: "Unit after a number: milligrams per deciliter")
        case "mmHg": String(localized: "mmHg", comment: "Unit after a number: millimeters of mercury")
        case "min": String(localized: "min", comment: "Unit after a number: minutes")
        case "ms": String(localized: "ms", comment: "Unit after a number: milliseconds")
        case "W": String(localized: "W", comment: "Unit after a number: watts")
        case "IU": String(localized: "IU", comment: "Unit after a number: international units, of insulin")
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
            return miles ? DisplayUnit(label: String(localized: "mi", comment: "Unit after a number: miles"), factor: 1 / 1_609.344) : DisplayUnit(label: String(localized: "km", comment: "Unit after a number: kilometers"), factor: 0.001)
        case ("m", "DistanceSwimming"):
            return us ? DisplayUnit(label: String(localized: "yd", comment: "Unit after a number: yards"), factor: 1 / 0.9144) : DisplayUnit(label: String(localized: "m", comment: "Unit after a number: meters"))
        case ("m", "Height"), ("m", "WaistCircumference"), ("m", "HipCircumference"), ("m", "WalkingStepLength"):
            return us ? DisplayUnit(label: String(localized: "in", comment: "Unit after a number: inches"), factor: 1 / 0.0254) : DisplayUnit(label: String(localized: "cm", comment: "Unit after a number: centimeters"), factor: 100)
        case ("m", "RunningStrideLength"), ("m", "UnderwaterDepth"), ("m", "SixMinuteWalkTestDistance"):
            return us ? DisplayUnit(label: String(localized: "ft", comment: "Unit after a number: feet"), factor: 1 / 0.3048) : DisplayUnit(label: String(localized: "m", comment: "Unit after a number: meters"))
        case ("m/s", _):
            return miles ? DisplayUnit(label: String(localized: "mph", comment: "Unit after a number: miles per hour"), factor: 3_600 / 1_609.344) : DisplayUnit(label: String(localized: "km/h", comment: "Unit after a number: kilometers per hour"), factor: 3.6)
        case ("kg", _) where us:
            return DisplayUnit(label: String(localized: "lb", comment: "Unit after a number: pounds"), factor: 1 / 0.45359237)
        case ("degC", _) where us:
            return DisplayUnit(label: "°F", factor: 1.8, offset: 32)
        case ("mL", _) where us:
            return DisplayUnit(label: String(localized: "fl oz", comment: "Unit after a number: US fluid ounces"), factor: 1 / 29.5735295625)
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

extension Sequence {
    /// In the order a person expects of names. Each name is looked up once, not
    /// at every comparison: a long list is sorted again whenever it is drawn.
    func sorted(byName name: (Element) -> String) -> [Element] {
        map { (element: $0, name: name($0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map(\.element)
    }
}

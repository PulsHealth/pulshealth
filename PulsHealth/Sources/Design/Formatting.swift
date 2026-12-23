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
        default: displayName
        }
    }

    /// What a stored value is multiplied by to be shown beside `plainUnit`.
    var displayFactor: Double { Self.displayFactor(unit: unitString) }

    /// HealthKit's percent is a fraction: 0.97 is 97%.
    static func displayFactor(unit: String?) -> Double { unit == "%" ? 100 : 1 }
}

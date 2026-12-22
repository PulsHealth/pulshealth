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
        case "ml/kg*min": "mL/kg·min"
        // One MET is 1 kcal per kilogram per hour.
        case "kcal/hr*kg": "MET"
        default: unitString
        }
    }

    /// What a stored value is multiplied by to be shown beside `plainUnit`.
    var displayFactor: Double { Self.displayFactor(unit: unitString) }

    /// HealthKit's percent is a fraction: 0.97 is 97%.
    static func displayFactor(unit: String?) -> Double { unit == "%" ? 100 : 1 }
}

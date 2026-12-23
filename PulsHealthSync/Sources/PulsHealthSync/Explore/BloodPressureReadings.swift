import Foundation
import HealthKit

/// One blood pressure reading: both numbers, in mmHg.
public struct BloodPressureReading: Sendable, Equatable {
    public var date: Date
    public var systolic: Double
    public var diastolic: Double

    public init(date: Date, systolic: Double, diastolic: Double) {
        self.date = date
        self.systolic = systolic
        self.diastolic = diastolic
    }

    /// One of the two numbers, as HealthKit stores it.
    struct Part {
        var date: Date
        var source: String
        var value: Double
    }

    /// HealthKit keeps the two numbers as samples of their own that share a
    /// time and a source. One without its partner is left out: half a reading
    /// has no range to draw.
    static func paired(systolic: [Part], diastolic: [Part]) -> [BloodPressureReading] {
        struct Key: Hashable { var date: Date; var source: String }
        var partners = Dictionary(grouping: diastolic) { Key(date: $0.date, source: $0.source) }
        return systolic.compactMap { upper in
            let key = Key(date: upper.date, source: upper.source)
            guard let lower = partners[key]?.first else { return nil }
            partners[key]?.removeFirst()
            return BloodPressureReading(date: upper.date, systolic: upper.value, diastolic: lower.value)
        }
    }
}

extension HealthExplorer {
    /// The blood pressure readings in `[from, to)`, oldest first. Needs read
    /// access to both numbers; without one of them there are none.
    public func bloodPressureReadings(from: Date, to: Date = Date()) async throws -> [BloodPressureReading] {
        func parts(_ type: HKQuantityTypeIdentifier) async throws -> [BloodPressureReading.Part] {
            try await readings(HKQuantityType(type), as: HKQuantitySample.self, from: from, to: to).map {
                .init(
                    date: $0.startDate, source: $0.sourceRevision.source.bundleIdentifier,
                    value: $0.quantity.doubleValue(for: .millimeterOfMercury()))
            }
        }
        async let systolic = parts(.bloodPressureSystolic)
        async let diastolic = parts(.bloodPressureDiastolic)
        return try await BloodPressureReading.paired(systolic: systolic, diastolic: diastolic)
    }
}

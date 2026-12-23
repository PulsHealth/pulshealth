import Foundation
import HealthKit

/// What the ECG page lists of one recording: Apple's own result, and nothing
/// PulsHealth worked out. The voltages are not read.
public struct ECGReading: Sendable, Equatable, Identifiable {
    public var id: UUID
    public var date: Date
    /// `HKElectrocardiogram.Classification.pulsName`.
    public var classification: String
    public var averageHeartRate: Double?

    public init(id: UUID = UUID(), date: Date, classification: String, averageHeartRate: Double?) {
        self.id = id
        self.date = date
        self.classification = classification
        self.averageHeartRate = averageHeartRate
    }
}

extension HealthExplorer {
    /// The ECGs recorded in `[from, to)`, oldest first.
    public func ecgReadings(from: Date, to: Date = Date()) async throws -> [ECGReading] {
        try await readings(.electrocardiogramType(), as: HKElectrocardiogram.self, from: from, to: to).map {
            ECGReading(
                id: $0.uuid, date: $0.startDate, classification: $0.classification.pulsName,
                averageHeartRate: $0.averageHeartRate?.doubleValue(for: .count().unitDivided(by: .minute())))
        }
    }
}

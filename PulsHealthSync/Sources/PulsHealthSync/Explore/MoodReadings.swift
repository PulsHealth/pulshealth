import Foundation
import HealthKit

/// What the State of Mind page draws of one entry.
public struct MoodReading: Sendable, Equatable {
    public var date: Date
    /// A mood for the whole day, rather than an emotion in the moment.
    public var isDaily: Bool
    /// -1, very unpleasant, to 1, very pleasant.
    public var valence: Double
    /// `HKStateOfMind.Label.pulsName` of each feeling chosen.
    public var feelings: [String]

    public init(date: Date, isDaily: Bool, valence: Double, feelings: [String]) {
        self.date = date
        self.isDaily = isDaily
        self.valence = valence
        self.feelings = feelings
    }
}

extension HealthExplorer {
    /// The State of Mind entries in `[from, to)`, oldest first; none before iOS 18.
    public func moodReadings(from: Date, to: Date = Date()) async throws -> [MoodReading] {
        guard #available(iOS 18.0, *) else { return [] }
        return try await readings(.stateOfMindType(), as: HKStateOfMind.self, from: from, to: to).map {
            MoodReading(
                date: $0.startDate, isDaily: $0.kind == .dailyMood, valence: $0.valence,
                feelings: $0.labels.map(\.pulsName))
        }
    }
}

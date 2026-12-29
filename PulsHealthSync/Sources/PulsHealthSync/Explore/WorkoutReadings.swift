import Foundation
import HealthKit

/// What the Workouts page lists of one workout.
public struct WorkoutReading: Sendable, Equatable, Identifiable {
    public var id: UUID
    public var start: Date
    /// `HKWorkoutActivityType.pulsName`.
    public var activity: String
    public var duration: TimeInterval
    public var energyKcal: Double?
    public var distanceMeters: Double?

    public init(
        id: UUID = UUID(), start: Date, activity: String, duration: TimeInterval,
        energyKcal: Double? = nil, distanceMeters: Double? = nil
    ) {
        self.id = id
        self.start = start
        self.activity = activity
        self.duration = duration
        self.energyKcal = energyKcal
        self.distanceMeters = distanceMeters
    }
}

extension HealthExplorer {
    /// Before anything Apple Health can hold: a start date for "all of it".
    public static var allTimeStart: Date { ExportPlan.allTimeFloor }

    /// The workouts that started in `[from, to)`, oldest first.
    public func workoutReadings(from: Date, to: Date = Date()) async throws -> [WorkoutReading] {
        guard let descriptor = HealthTypeCatalog.descriptor(for: HealthTypeCatalog.workoutIdentifier) else { return [] }
        return try await readings(.workoutType(), as: HKWorkout.self, from: from, to: to).map { workout in
            let scanned = SampleScanner.reduce(workout, descriptor: descriptor)
            return WorkoutReading(
                id: workout.uuid, start: workout.startDate, activity: scanned.label ?? "other",
                duration: workout.duration, energyKcal: scanned.energyKcal, distanceMeters: scanned.distanceMeters)
        }
    }
}

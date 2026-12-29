import Foundation
import HealthKit

/// One workout with everything recorded during it, as the sync would map it:
/// what a workout's page draws and what its files are written from. Held in
/// memory only.
public struct WorkoutContents: Sendable, Equatable {
    public var sample: SyncSample
    /// GPS points in time order; empty for a workout without a route.
    public var route: [RoutePoint]
    /// Readings during the workout, a type at a time (long ones in several payloads).
    public var series: [WorkoutSeriesPayload]
    /// iOS has not been asked yet about the route or about one of the types
    /// recorded, so more may come with access.
    public var needsAccess: Bool
    /// Heart rate in the minutes after it ended. For the page only, like `zones`:
    /// neither is part of the workout's files.
    public var recovery: [SeriesPoint] = []
    /// Time in the person's own heart rate zones, from the lowest; empty before
    /// iOS 27, which is the first to tell apps what they are.
    public var zones: [WorkoutZone] = []

    /// How long a watch keeps measuring after a workout.
    public static let recoveryTime: TimeInterval = 180

    public init(
        sample: SyncSample, route: [RoutePoint] = [], series: [WorkoutSeriesPayload] = [], needsAccess: Bool = false
    ) {
        self.sample = sample
        self.route = route.sorted { $0.t < $1.t }
        self.series = series
        self.needsAccess = needsAccess
    }

    public var detail: WorkoutDetail {
        sample.workout ?? WorkoutDetail(
            activityType: "other", duration: sample.end.timeIntervalSince(sample.start))
    }

    /// How far it went: walking, running and cycling are the workout's own
    /// total, swimming only one of its statistics.
    public var distance: (type: String, meters: Double)? {
        let stats = detail.statistics ?? [:]
        let own = WorkoutFile.distanceTypes.compactMap { type in stats[type].map { (type: type, meters: $0) } }
            .max { $0.meters < $1.meters }
        guard let own, own.meters > 0 else {
            return detail.totalDistanceMeters.map { (HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue, $0) }
        }
        return own
    }

    /// The route in pieces, a new one after each pause.
    public var routeSegments: [[RoutePoint]] { WorkoutFile.segments(of: self) }

    /// The readings of one type, in time order.
    public func points(_ type: String) -> [SeriesPoint] {
        series.filter { $0.type == type }.flatMap(\.points).sorted { $0.t < $1.t }
    }
}

extension HealthExplorer {
    /// One workout's route, readings and statistics, or nil when HealthKit has
    /// no such workout (deleted since, or no longer readable).
    public func workoutContents(id: UUID) async throws -> WorkoutContents? {
        try await checkAvailability()
        do {
            let workouts = try await HKSampleQueryDescriptor(
                predicates: [.workout(HKQuery.predicateForObject(with: id))], sortDescriptors: [], limit: 1)
                .result(for: healthStore)
            guard let workout = workouts.first else { return nil }
            guard var contents = try await Self.contents(of: workout, in: healthStore) else { return nil }
            await addPageDetails(to: &contents, of: workout)
            return contents
        } catch {
            throw Self.wrap(error)
        }
    }

    /// What was recorded, with nothing left out because one part of it cannot
    /// be read: only a locked phone or a cancelled task ends it.
    static func contents(of workout: HKWorkout, in healthStore: HKHealthStore) async throws -> WorkoutContents? {
        guard let descriptor = HealthTypeCatalog.descriptor(for: HealthTypeCatalog.workoutIdentifier),
              var sample = SampleMapper.map(workout, descriptor: descriptor) else { return nil }
        let enricher = SeriesEnricher(healthStore: healthStore)
        var needsAccess = false
        var route: [RoutePoint] = []
        do {
            route = try await enricher.routePayloads(for: workout).flatMap(\.points)
        } catch let error as HKError where error.code == .errorAuthorizationNotDetermined {
            needsAccess = true
        } catch {
            if SeriesEnricher.isPhaseAbortingError(error) { throw error }
        }
        var access = WorkoutStreamAccess()
        let series = try await enricher.seriesPayloads(for: workout, access: &access)
        if #available(iOS 18.0, *) {
            // As in a sync, under the types' own names.
            let effort = await enricher.effortScores(for: workout)
            if !effort.isEmpty {
                let statistics = sample.workout?.statistics ?? [:]
                sample.workout?.statistics = statistics.merging(effort) { own, _ in own }
            }
        }
        return WorkoutContents(
            sample: sample, route: route, series: series,
            needsAccess: needsAccess || !access.undeterminedTypes.isEmpty)
    }
}

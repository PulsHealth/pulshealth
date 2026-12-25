import CoreLocation
import HealthKit
import SwiftUI

/// Adds made-up readings to the simulator's Health app, for trying PulsHealth
/// by hand. `pulsseed://WHAT` says what; the README lists it.
@main struct Seeder: App {
    @State private var state = "idle"

    var body: some Scene {
        WindowGroup {
            Text(state)
                .accessibilityIdentifier("state")
                .onOpenURL { url in
                    let what = url.host() ?? ""
                    Task {
                        state = "working"
                        do { state = "done \(what)\(try await run(what))" } catch { state = "failed \(error)" }
                    }
                }
        }
    }
}

private let store = HKHealthStore()
private let kilograms = HKUnit.gramUnit(with: .kilo)
private let beatsPerMinute = HKUnit.count().unitDivided(by: .minute())

/// Every type `run` writes. Health asks about each new one once.
private let share: Set<HKSampleType> = [
    HKQuantityType(.bodyMass), HKQuantityType(.stepCount), HKQuantityType(.restingHeartRate),
    HKQuantityType(.heartRateVariabilitySDNN), HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate),
    HKQuantityType(.distanceWalkingRunning), HKQuantityType(.distanceCycling), HKCategoryType(.sleepAnalysis),
    HKWorkoutType.workoutType(), HKSeriesType.workoutRoute(),
]

/// Adds or deletes what the link names. Returns a note for the screen, empty
/// when there is nothing to say.
private func run(_ what: String) async throws -> String {
    try await store.requestAuthorization(toShare: share, read: [])
    switch what {
    case "first":
        try await store.save([74.1, 74.4, 73.9, 74.6, 74.5].enumerated().map {
            sample(.bodyMass, $1, kilograms, hoursAgo: Double($0) * 48 + 2)
        })
        try await store.save([1_384, 872, 2_051, 1_167, 640, 1_730].enumerated().map {
            sample(.stepCount, $1, .count(), hoursAgo: Double($0) * 24 + 1, lasting: 600)
        })
        try await store.save([54, 57, 53, 55].enumerated().map {
            sample(.restingHeartRate, $1, beatsPerMinute, hoursAgo: Double($0) * 24 + 3)
        })
        try await store.save([61.4, 43.8, 66.2, 52.7].enumerated().map {
            sample(.heartRateVariabilitySDNN, $1, .secondUnit(with: .milli), hoursAgo: Double($0) * 24 + 3)
        })
        try await add(SamplePerson.load().latest("running"), endingAt: Date().addingTimeInterval(-30 * 3_600))
        try await add(SamplePerson.load().latest("functional_strength_training"), endingAt: Date().addingTimeInterval(-54 * 3_600))
    case "month":
        let person = try SamplePerson.load()
        let samples = person.samples(), workouts = person.recentWorkouts()
        try await store.save(samples)
        for (workout, end) in workouts { try await add(workout, endingAt: end) }
        return ": \(samples.count) readings, \(workouts.count) workouts"
    case "heart":
        try await store.save(sample(.restingHeartRate, 61, beatsPerMinute, hoursAgo: 0.0005))
    case "run":
        try await add(SamplePerson.load().latest("running"), endingAt: Date().addingTimeInterval(-180))
    case _ where what.hasPrefix("delete-"):
        // Every weight of exactly this value that Seeder added.
        guard let value = weight(String(what.dropFirst("delete-".count))) else { throw Unknown(what: what) }
        let same = HKQuery.predicateForQuantitySamples(
            with: .equalTo, quantity: HKQuantity(unit: kilograms, doubleValue: value))
        let count = try await store.deleteObjects(of: HKQuantityType(.bodyMass), predicate: same)
        return ": \(count) deleted"
    default:
        guard let value = weight(what) else { throw Unknown(what: what) }
        try await store.save(sample(.bodyMass, value, kilograms, hoursAgo: 0.0005))
    }
    return ""
}

private struct Unknown: Error { let what: String }

private func weight(_ text: String) -> Double? { Double(text.replacingOccurrences(of: "kg", with: "")) }

private func sample(
    _ type: HKQuantityTypeIdentifier, _ value: Double, _ unit: HKUnit, hoursAgo: Double, lasting: TimeInterval = 0
) -> HKQuantitySample {
    let end = Date().addingTimeInterval(-hoursAgo * 3600)
    return HKQuantitySample(
        type: HKQuantityType(type), quantity: HKQuantity(unit: unit, doubleValue: value),
        start: end.addingTimeInterval(-lasting), end: end)
}

/// With its heart rates, energy and distance, and its route if it has one.
private func add(_ workout: SamplePerson.Workout, endingAt end: Date) async throws {
    let configuration = HKWorkoutConfiguration()
    configuration.activityType = workout.activity
    let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
    let start = end.addingTimeInterval(-workout.span)
    var samples = workout.heartRates(from: start)
    samples.append(HKQuantitySample(
        type: HKQuantityType(.activeEnergyBurned), quantity: HKQuantity(unit: .kilocalorie(), doubleValue: workout.kcal),
        start: start, end: end))
    if let meters = workout.m {
        samples.append(HKQuantitySample(
            type: HKQuantityType(workout.activity == .cycling ? .distanceCycling : .distanceWalkingRunning),
            quantity: HKQuantity(unit: .meter(), doubleValue: meters), start: start, end: end))
    }
    try await builder.beginCollection(at: start)
    try await builder.addSamples(samples)
    try await builder.endCollection(at: end)
    let locations = workout.locations(from: start)
    guard let saved = try await builder.finishWorkout(), !locations.isEmpty else { return }
    let route = HKWorkoutRouteBuilder(healthStore: store, device: nil)
    try await route.insertRouteData(locations)
    _ = try await route.finishRoute(with: saved, metadata: nil)
}

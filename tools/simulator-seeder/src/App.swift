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
    HKQuantityType(.heartRateVariabilitySDNN), HKQuantityType(.activeEnergyBurned),
    HKWorkoutType.workoutType(), HKSeriesType.workoutRoute(),
]

/// Adds or deletes what the link names. Returns a note for the screen, empty
/// when there is nothing to say.
private func run(_ what: String) async throws -> String {
    try await store.requestAuthorization(toShare: share, read: [])
    switch what {
    case "first":
        try await store.save((0..<5).map { sample(.bodyMass, 70 + Double($0) / 10, kilograms, hoursAgo: Double($0) * 48 + 2) })
        try await store.save((0..<6).map {
            sample(.stepCount, 1000 + Double($0) * 100, .count(), hoursAgo: Double($0) * 24 + 1, lasting: 600)
        })
        try await store.save((0..<4).map {
            sample(.restingHeartRate, 55 + Double($0), beatsPerMinute, hoursAgo: Double($0) * 24 + 3)
        })
        try await store.save((0..<4).map {
            sample(.heartRateVariabilitySDNN, 45 + Double($0), .secondUnit(with: .milli), hoursAgo: Double($0) * 24 + 3)
        })
        try await addWorkout(.running, hoursAgo: 30, withRoute: true)
        try await addWorkout(.functionalStrengthTraining, hoursAgo: 54, withRoute: false)
    case "heart":
        try await store.save(sample(.restingHeartRate, 61, beatsPerMinute, hoursAgo: 0.0005))
    case "run":
        try await addWorkout(.running, hoursAgo: 0.05, withRoute: true)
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

/// Half an hour long. The route is a straight line out at sea.
private func addWorkout(_ activity: HKWorkoutActivityType, hoursAgo: Double, withRoute: Bool) async throws {
    let configuration = HKWorkoutConfiguration()
    configuration.activityType = activity
    let builder = HKWorkoutBuilder(healthStore: store, configuration: configuration, device: .local())
    let end = Date().addingTimeInterval(-hoursAgo * 3600), start = end.addingTimeInterval(-1800)
    try await builder.beginCollection(at: start)
    try await builder.addSamples([
        HKQuantitySample(
            type: HKQuantityType(.activeEnergyBurned), quantity: HKQuantity(unit: .kilocalorie(), doubleValue: 220),
            start: start, end: end)
    ])
    try await builder.endCollection(at: end)
    guard let workout = try await builder.finishWorkout(), withRoute else { return }
    let route = HKWorkoutRouteBuilder(healthStore: store, device: nil)
    try await route.insertRouteData((0..<30).map {
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: Double($0) / 5000, longitude: Double($0) / 5000), altitude: 0,
            horizontalAccuracy: 5, verticalAccuracy: 5, timestamp: start.addingTimeInterval(Double($0) * 60))
    })
    _ = try await route.finishRoute(with: workout, metadata: nil)
}

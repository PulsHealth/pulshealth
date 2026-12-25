import CoreLocation
import Foundation
import HealthKit

/// The invented person of `web/lib/sampleYear.json`, whose readings look
/// recorded and whose runs follow real streets (© OpenStreetMap contributors).
/// `scripts/demo-data/README.md` says how the file is made.
struct SamplePerson: Decodable {
    /// A sum, or a mean with the lowest, the highest and how many readings.
    struct Bucket: Decodable {
        let value: Double, lowest: Double?, highest: Double?

        init(from decoder: Decoder) throws {
            if let number = try? decoder.singleValueContainer().decode(Double.self) {
                (value, lowest, highest) = (number, nil, nil)
            } else {
                let numbers = try decoder.singleValueContainer().decode([Double].self)
                (value, lowest, highest) = (numbers[0], numbers[1], numbers[2])
            }
        }
    }

    struct Night: Decodable {
        /// Seconds from midnight, and what follows, such as "c35d24": half minutes of each stage.
        let start: Double, stages: String

        init(from decoder: Decoder) throws {
            var parts = try decoder.unkeyedContainer()
            start = try parts.decode(Double.self)
            stages = try parts.decode(String.self)
        }
    }

    struct Workout: Decodable {
        let type: String, day: Int, sec: Double, span: Double, kcal: Double, m: Double?
        /// Five numbers a point: seconds, latitude and longitude (1e-5°) since the
        /// one before, then height in decimetres and speed in dm/s.
        let route: [Double]?
        /// Two numbers a reading: seconds since the one before, and the value.
        let series: [String: [Double]]?
    }

    let days: Int
    let daily: [String: [Bucket?]]
    let hourly: [String: [Bucket?]]
    let sleep: [Night?]
    let workouts: [Workout]

    static func load() throws -> SamplePerson {
        guard let file = Bundle.main.url(forResource: "sampleYear", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(SamplePerson.self, from: Data(contentsOf: file))
    }

    /// The hour-by-hour days at the end, laid so that the last one is today.
    func samples() -> [HKSample] {
        let calendar = Calendar.current, now = Date()
        let kept = (hourly.values.first?.count ?? 0) / 24
        func midnight(_ day: Int) -> Date {
            calendar.date(byAdding: .day, value: day - (days - 1), to: calendar.startOfDay(for: now))!
        }
        let recent = recentWorkouts()
        func inWorkouts(_ name: String, from start: Date) -> Double {
            recent.reduce(0) { sum, item in
                let (workout, end) = item
                let whole = name.hasSuffix("ActiveEnergyBurned") ? workout.kcal
                    : name.hasSuffix("DistanceWalkingRunning") && workout.type != "cycling" ? workout.m ?? 0 : 0
                let first = max(start, end.addingTimeInterval(-workout.span)), last = min(start.addingTimeInterval(3_600), end)
                return sum + whole * max(0, last.timeIntervalSince(first)) / workout.span
            }
        }
        var all: [HKSample] = []
        for (name, unit, isSum) in SamplePerson.kinds {
            let type = HKQuantityType(HKQuantityTypeIdentifier(rawValue: name))
            func add(_ value: Double, at start: Date, lasting: TimeInterval = 0) {
                all.append(HKQuantitySample(
                    type: type, quantity: HKQuantity(unit: unit, doubleValue: value),
                    start: start, end: start.addingTimeInterval(lasting)))
            }
            for (hour, bucket) in (hourly[name] ?? []).enumerated() {
                guard let bucket else { continue }
                let start = midnight(days - kept + hour / 24).addingTimeInterval(Double(hour % 24) * 3_600)
                if isSum {
                    // A workout brings its own energy and distance.
                    let rest = bucket.value - inWorkouts(name, from: start)
                    if rest > 0 { add(rest, at: start.addingTimeInterval(120), lasting: 3_300) }
                } else {
                    add(bucket.value, at: start.addingTimeInterval(1_790))
                    // The mean, and the hour's lowest and highest at uneven minutes.
                    if let low = bucket.lowest { add(low, at: start.addingTimeInterval(Double(300 + hour * 37 % 1_200))) }
                    if let high = bucket.highest { add(high, at: start.addingTimeInterval(Double(2_000 + hour * 53 % 1_400))) }
                }
            }
        }
        let stages: [Character: HKCategoryValueSleepAnalysis] = ["c": .asleepCore, "d": .asleepDeep, "r": .asleepREM, "a": .awake]
        for day in (days - kept)..<days {
            guard let night = sleep[day] else { continue }
            var start = midnight(day).addingTimeInterval(night.start)
            for part in night.stages.matches(of: /([cdra])(\d+)/) {
                let end = start.addingTimeInterval(Double(part.2)! * 30)
                all.append(HKCategorySample(
                    type: HKCategoryType(.sleepAnalysis), value: stages[part.1.first!]!.rawValue, start: start, end: end))
                start = end
            }
        }
        return all.filter { $0.endDate <= now }
    }

    /// Those of the same days, each with when it ended.
    func recentWorkouts() -> [(workout: Workout, end: Date)] {
        let calendar = Calendar.current, now = Date()
        let kept = (hourly.values.first?.count ?? 0) / 24
        return workouts.filter { $0.day >= days - kept && $0.series != nil }.compactMap { workout in
            let day = calendar.date(byAdding: .day, value: workout.day - (days - 1), to: calendar.startOfDay(for: now))!
            let end = day.addingTimeInterval(workout.sec + workout.span)
            return end <= now ? (workout, end) : nil
        }
    }

    /// The newest workout of a kind.
    func latest(_ type: String) -> Workout { workouts.last { $0.type == type && $0.series != nil }! }

    private static let kinds: [(String, HKUnit, Bool)] = [
        ("HKQuantityTypeIdentifierStepCount", .count(), true),
        ("HKQuantityTypeIdentifierDistanceWalkingRunning", .meter(), true),
        ("HKQuantityTypeIdentifierActiveEnergyBurned", .kilocalorie(), true),
        ("HKQuantityTypeIdentifierHeartRate", .count().unitDivided(by: .minute()), false),
        ("HKQuantityTypeIdentifierRestingHeartRate", .count().unitDivided(by: .minute()), false),
        ("HKQuantityTypeIdentifierHeartRateVariabilitySDNN", .secondUnit(with: .milli), false),
        ("HKQuantityTypeIdentifierBodyMass", .gramUnit(with: .kilo), false),
    ]
}

extension SamplePerson.Workout {
    var activity: HKWorkoutActivityType {
        switch type {
        case "running": .running
        case "cycling": .cycling
        case "walking": .walking
        case "hiking": .hiking
        default: .functionalStrengthTraining
        }
    }

    func heartRates(from start: Date) -> [HKQuantitySample] {
        let flat = series?["HeartRate"] ?? []
        var seconds = 0.0
        return stride(from: 0, to: flat.count, by: 2).map { at in
            seconds += flat[at]
            let time = start.addingTimeInterval(seconds)
            return HKQuantitySample(
                type: HKQuantityType(.heartRate),
                quantity: HKQuantity(unit: .count().unitDivided(by: .minute()), doubleValue: flat[at + 1]), start: time, end: time)
        }
    }

    func locations(from start: Date) -> [CLLocation] {
        let flat = route ?? []
        var (seconds, latitude, longitude) = (0.0, 0.0, 0.0)
        return stride(from: 0, to: flat.count, by: 5).map { at in
            seconds += flat[at]
            latitude += flat[at + 1]
            longitude += flat[at + 2]
            return CLLocation(
                coordinate: CLLocationCoordinate2D(latitude: latitude / 1e5, longitude: longitude / 1e5),
                altitude: flat[at + 3] / 10, horizontalAccuracy: 4, verticalAccuracy: 3, course: -1, speed: flat[at + 4] / 10,
                timestamp: start.addingTimeInterval(seconds))
        }
    }
}

#if DEBUG
import Foundation

/// The invented person behind the sample screens, a year of days that belong
/// together: `SampleYearData`, laid so that its last day with the right weekday
/// is today.
enum SampleYear {
    struct Day: Sendable {
        /// In the order of `SampleYearData.days`; nil is a day without a reading.
        fileprivate let cells: [Double?]

        var steps: Double? { cells[0] }
        var activeKcal: Double? { cells[1] }
        var exerciseMinutes: Double? { cells[2] }
        var standHours: Double? { cells[3] }
        var cyclingMeters: Double? { cells[4] }
        /// Minutes from midnight, negative before it; nil without a watch at night.
        var bedtime: Double? { cells[11] }
        var coreMinutes: Double { cells[12] ?? 0 }
        var deepMinutes: Double { cells[13] ?? 0 }
        var remMinutes: Double { cells[14] ?? 0 }
        var awakeMinutes: Double { cells[15] ?? 0 }

        /// The day's value of a type the sample holds, by its short name.
        func value(_ type: String, lowest: Bool = false, highest: Bool = false) -> Double? {
            switch type {
            case "StepCount": steps
            case "ActiveEnergyBurned": activeKcal
            case "AppleExerciseTime": exerciseMinutes
            case "DistanceCycling": cyclingMeters
            case "HeartRate": lowest ? cells[6] : highest ? cells[7] : cells[5]
            case "RestingHeartRate": cells[8]
            case "HeartRateVariabilitySDNN": cells[9]
            case "BodyMass": cells[10]
            default: nil
            }
        }
    }

    struct Workout: Sendable {
        let activity: String
        let daysAgo: Int
        let startMinute: Double
        let minutes: Double
        let kcal: Double
        let meters: Double?
    }

    static let types: Set<String> = [
        "StepCount", "ActiveEnergyBurned", "AppleExerciseTime", "DistanceCycling", "HeartRate",
        "RestingHeartRate", "HeartRateVariabilitySDNN", "BodyMass",
    ]

    private static let days: [Day] = SampleYearData.days.split(separator: "\n").map { line in
        Day(cells: line.split(separator: ",", omittingEmptySubsequences: false).map { Double($0) })
    }

    /// The first day of the sample is a Monday, so today is the last day of the
    /// same weekday.
    private static let today: Int = {
        let sinceMonday = (Calendar.current.component(.weekday, from: ExploreFixtures.now) + 5) % 7
        let last = days.count - 1
        return last - (last - sinceMonday) % 7
    }()

    /// The day that many days before today. Further back than the sample goes,
    /// it starts over.
    static func day(_ daysAgo: Int) -> Day {
        let index = (today - daysAgo) % days.count
        return days[index < 0 ? index + days.count : index]
    }

    /// Oldest first.
    static let workouts: [Workout] = SampleYearData.workouts.split(separator: "\n").compactMap { line in
        let cells = line.split(separator: ",", omittingEmptySubsequences: false)
        guard cells.count == 6, let day = Int(cells[1]), day <= today,
            let start = Double(cells[2]), let minutes = Double(cells[3]), let kcal = Double(cells[4])
        else { return nil }
        return Workout(
            activity: String(cells[0]), daysAgo: today - day, startMinute: start, minutes: minutes, kcal: kcal,
            meters: Double(cells[5]))
    }

    /// Rows of a workout's curve, each written as the step from the row before.
    static func curve(_ text: String, columns: Int) -> [[Double]] {
        var last = [Double](repeating: 0, count: columns)
        return text.split(whereSeparator: \.isWhitespace).map { row in
            let steps = row.split(separator: ",").compactMap { Double($0) }
            last = zip(last, steps).map(+)
            return last
        }
    }

    /// Ups and downs for what the sample doesn't hold: around 0, mostly within
    /// 1 and rarely past 2. Neighbours resemble each other a little, as days
    /// do, and nothing comes back at a regular distance.
    static func wander(_ index: Int, _ series: String) -> Double {
        let seed = series.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        let slow = (0..<7).reduce(0.0) { $0 + normal(seed &+ 1, index + $1) } / 7.0.squareRoot()
        return 0.75 * normal(seed, index) + 0.66 * slow
    }

    /// A normally distributed number that is always the same for a seed and an index.
    private static func normal(_ seed: UInt64, _ index: Int) -> Double {
        func uniform(_ salt: UInt64) -> Double {
            var z = seed &+ UInt64(bitPattern: Int64(index)) &* 0x9E37_79B9_7F4A_7C15 &+ salt
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
        return (-2 * log(1 - uniform(1))).squareRoot() * cos(2 * .pi * uniform(2))
    }
}
#endif

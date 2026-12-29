import Foundation
import HealthKit

/// One workout as the file training apps open: GPX with its route, or TCX for
/// a workout without one, which GPX cannot describe. Pure: no HealthKit query,
/// no file.
///
/// Texts in the files are English, like everything an export writes.
public enum WorkoutFile {
    public enum Format: String, Sendable {
        case gpx, tcx
        public var title: String { rawValue.uppercased() }
    }

    public static func format(for workout: WorkoutContents) -> Format {
        workout.route.count > 1 ? .gpx : .tcx
    }

    /// The whole file, in `format(for:)`.
    public static func data(for workout: WorkoutContents) -> Data {
        Data((format(for: workout) == .gpx ? gpx(workout) : tcx(workout)).utf8)
    }

    /// "2026-12-14-0732-strength-training", without an extension: the day and
    /// time it started, in the phone's zone, so that names sort.
    public static func baseName(for workout: WorkoutContents, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return "\(formatter.string(from: workout.sample.start))-"
            + workout.detail.activityType.replacingOccurrences(of: "_", with: "-")
    }

    // MARK: - GPX

    /// GPX 1.1. Heart rate and cadence are Garmin's extension and power is the
    /// bare element Strava writes: what the apps that read these files look for.
    static func gpx(_ workout: WorkoutContents) -> String {
        let heartRate = Track(workout.points(heartRateType))
        let cadence = Track(workout.points(cadenceType))
        let power = Track(power(of: workout))
        var out = """
            <?xml version="1.0" encoding="UTF-8"?>
            <gpx version="1.1" creator="PulsHealth" xmlns="http://www.topografix.com/GPX/1/1" \
            xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1">
            <metadata><time>\(time(workout.sample.start))</time></metadata>
            <trk><name>\(escape(name(of: workout.detail.activityType)))</name>\
            <type>\(escape(workout.detail.activityType))</type>

            """
        for segment in segments(of: workout) {
            out += "<trkseg>\n"
            for point in segment {
                out += "<trkpt lat=\"\(fixed(point.lat, 7))\" lon=\"\(fixed(point.lon, 7))\">"
                if let alt = point.alt { out += "<ele>\(fixed(alt, 1))</ele>" }
                out += "<time>\(time(point.t))</time>"
                let hr = heartRate.value(at: point.t), cad = cadence.value(at: point.t), watts = power.value(at: point.t)
                if hr != nil || cad != nil || watts != nil {
                    out += "<extensions>"
                    if let watts { out += "<power>\(whole(watts))</power>" }
                    if hr != nil || cad != nil {
                        out += "<gpxtpx:TrackPointExtension>"
                        if let hr { out += "<gpxtpx:hr>\(whole(hr))</gpxtpx:hr>" }
                        if let cad { out += "<gpxtpx:cad>\(whole(cad))</gpxtpx:cad>" }
                        out += "</gpxtpx:TrackPointExtension>"
                    }
                    out += "</extensions>"
                }
                out += "</trkpt>\n"
            }
            out += "</trkseg>\n"
        }
        return out + "</trk>\n</gpx>\n"
    }

    /// A new segment after each pause, so that no app draws a line, or counts a
    /// distance, from where it was paused to where it went on.
    static func segments(of workout: WorkoutContents) -> [[RoutePoint]] {
        let pauses = (workout.detail.events ?? []).filter { $0.type == "pause" }.map(\.start).sorted()
        var segments: [[RoutePoint]] = []
        var next = pauses.startIndex
        for point in workout.route {
            var starts = segments.isEmpty
            while next < pauses.endIndex, pauses[next] <= point.t {
                starts = true
                next += 1
            }
            if starts { segments.append([]) }
            segments[segments.count - 1].append(point)
        }
        return segments
    }

    // MARK: - TCX

    /// Garmin's Training Center format, with the workout as one lap: time,
    /// distance and energy, and a point per heart rate reading.
    static func tcx(_ workout: WorkoutContents) -> String {
        let detail = workout.detail
        let start = workout.sample.start
        let heartRate = workout.points(heartRateType)
        let watts = Track(power(of: workout))
        let distances = workout.series
            .filter { distanceTypes.contains($0.type) }.flatMap(\.points).sorted { $0.t < $1.t }
        // Readings from before a workout was saved, or after, are in no app's lap.
        var times = (heartRate.isEmpty ? distances : heartRate).map(\.t)
            .filter { $0 >= start && $0 <= workout.sample.end }
        if times.isEmpty { times = [start, workout.sample.end] }
        let stat = detail.statisticsDetail?[heartRateType]

        var out = """
            <?xml version="1.0" encoding="UTF-8"?>
            <TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">
            <Activities><Activity Sport="\(sport(of: detail.activityType))"><Id>\(time(start))</Id>
            <Lap StartTime="\(time(start))"><TotalTimeSeconds>\(fixed(detail.duration, 1))</TotalTimeSeconds>\
            <DistanceMeters>\(fixed(workout.distance?.meters ?? 0, 1))</DistanceMeters>\
            <Calories>\(Swift.min(whole(detail.totalEnergyKcal ?? 0), 65_535))</Calories>
            """
        if let average = stat?.avg { out += "<AverageHeartRateBpm><Value>\(beats(average))</Value></AverageHeartRateBpm>" }
        if let highest = stat?.max { out += "<MaximumHeartRateBpm><Value>\(beats(highest))</Value></MaximumHeartRateBpm>" }
        out += "<Intensity>Active</Intensity><TriggerMethod>Manual</TriggerMethod>\n<Track>\n"
        let pulse = Track(heartRate)
        var covered = 0.0, next = distances.startIndex
        for t in times {
            while next < distances.endIndex, distances[next].t <= t {
                covered += distances[next].value
                next += 1
            }
            out += "<Trackpoint><Time>\(time(t))</Time>"
            if !distances.isEmpty { out += "<DistanceMeters>\(fixed(covered, 1))</DistanceMeters>" }
            if let bpm = pulse.value(at: t) { out += "<HeartRateBpm><Value>\(beats(bpm))</Value></HeartRateBpm>" }
            if let watts = watts.value(at: t) {
                out += "<Extensions><TPX xmlns=\"http://www.garmin.com/xmlschemas/ActivityExtension/v2\">"
                    + "<Watts>\(whole(watts))</Watts></TPX></Extensions>"
            }
            out += "</Trackpoint>\n"
        }
        return out + """
            </Track></Lap>
            <Notes>\(escape(name(of: detail.activityType)))</Notes></Activity></Activities>
            </TrainingCenterDatabase>

            """
    }

    /// TCX knows three.
    private static func sport(of activity: String) -> String {
        switch activity {
        case "running": "Running"
        case "cycling": "Biking"
        default: "Other"
        }
    }

    // MARK: - Shared

    static let heartRateType = HKQuantityTypeIdentifier.heartRate.rawValue
    private static let cadenceType = HKQuantityTypeIdentifier.cyclingCadence.rawValue
    static let distanceTypes: Set<String> = [
        HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue,
        HKQuantityTypeIdentifier.distanceCycling.rawValue,
        HKQuantityTypeIdentifier.distanceSwimming.rawValue,
    ]

    private static func power(of workout: WorkoutContents) -> [SeriesPoint] {
        let cycling = workout.points(HKQuantityTypeIdentifier.cyclingPower.rawValue)
        return cycling.isEmpty ? workout.points(HKQuantityTypeIdentifier.runningPower.rawValue) : cycling
    }

    /// "Strength Training" for `strength_training`, in English: it becomes the
    /// activity's title in the app that opens the file.
    static func name(of activity: String) -> String {
        if activity == "hiit" { return "HIIT" }
        if activity == "other" || activity.hasPrefix("activity_") { return "Workout" }
        return activity.split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    /// Whole seconds in UTC, which every reader takes.
    private static func time(_ date: Date) -> String { date.formatted(.iso8601) }

    /// A point as a decimal separator, never an exponent.
    private static func fixed(_ value: Double, _ digits: Int) -> String { String(format: "%.\(digits)f", value) }

    private static func whole(_ value: Double) -> Int {
        value.isFinite ? Int(Swift.min(Swift.max(value.rounded(), 0), 1_000_000)) : 0
    }

    /// TCX keeps a heart rate in one byte, and not zero.
    private static func beats(_ value: Double) -> Int { Swift.min(Swift.max(whole(value), 1), 255) }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    /// Readings to look up by time: the nearest one, unless it is too far away
    /// to say anything about that moment.
    struct Track {
        /// The Watch reads the heart every few seconds during a workout.
        static let reach: TimeInterval = 30
        private let points: [SeriesPoint]

        /// In time order.
        init(_ points: [SeriesPoint]) { self.points = points }

        func value(at date: Date) -> Double? {
            var low = 0, high = points.count
            while low < high {
                let middle = (low + high) / 2
                if points[middle].t < date { low = middle + 1 } else { high = middle }
            }
            let near = [low - 1, low].filter(points.indices.contains).map { points[$0] }
                .min { abs($0.t.timeIntervalSince(date)) < abs($1.t.timeIntervalSince(date)) }
            guard let near, abs(near.t.timeIntervalSince(date)) <= Self.reach else { return nil }
            return near.value
        }
    }
}

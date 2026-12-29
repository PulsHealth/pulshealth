import Foundation
import HealthKit

/// One kilometer or mile of a workout, or whatever its last one came to.
public struct WorkoutSplit: Sendable, Equatable {
    public var meters: Double
    /// Without the pauses.
    public var duration: TimeInterval
    public var heartRate: Double?
}

/// One of the person's own heart rate zones, and the time spent in it.
public struct WorkoutZone: Sendable, Equatable {
    /// Beats per minute; nil below the lowest zone's and above the highest one's.
    public var lower: Double?
    public var upper: Double?
    public var duration: TimeInterval

    public init(lower: Double?, upper: Double?, duration: TimeInterval) {
        self.lower = lower
        self.upper = upper
        self.duration = duration
    }
}

/// The lowest and highest reading within one step of a chart.
public struct ReadingSpan: Sendable, Equatable {
    public var t: Date
    public var low: Double
    public var high: Double
}

extension WorkoutContents {
    private static let heartRateType = HKQuantityTypeIdentifier.heartRate.rawValue

    /// When it was moving on rather than paused. Whether the pauses the watch
    /// makes by itself count is up to the app that recorded it: the reading
    /// that comes closer to the workout's own duration is taken.
    var activeIntervals: [DateInterval] {
        let own = intervals(pausing: ["pause"], resuming: ["resume"])
        let all = intervals(pausing: ["pause", "motionPaused"], resuming: ["resume", "motionResumed"])
        func error(_ intervals: [DateInterval]) -> TimeInterval {
            abs(intervals.map(\.duration).reduce(0, +) - detail.duration)
        }
        return error(all) < error(own) ? all : own
    }

    private func intervals(pausing: Set<String>, resuming: Set<String>) -> [DateInterval] {
        var out: [DateInterval] = [], since: Date? = sample.start
        for event in (detail.events ?? []).sorted(by: { $0.start < $1.start })
        where event.start >= sample.start && event.start <= sample.end {
            if pausing.contains(event.type), let start = since {
                out.append(DateInterval(start: start, end: event.start))
                since = nil
            } else if resuming.contains(event.type), since == nil {
                since = event.start
            }
        }
        if let since, since <= sample.end { out.append(DateInterval(start: since, end: sample.end)) }
        return out
    }

    /// Times and heart rate of every `length` meters. Empty when the distance
    /// was not recorded along the way, or its pieces do not add up to the total:
    /// a split made up from an average would look like a measured one.
    public func splits(every length: Double) -> [WorkoutSplit] {
        guard length > 0, let distance else { return [] }
        let points = points(distance.type).filter { $0.t >= sample.start && $0.t < sample.end && $0.value > 0 }
        let total = points.map(\.value).reduce(0, +)
        guard points.count > 1, total > length, abs(total - distance.meters) < 0.05 * distance.meters else { return [] }
        let active = activeIntervals, beats = self.points(Self.heartRateType)

        func split(from start: Date, to end: Date, meters: Double) -> WorkoutSplit {
            let window = DateInterval(start: start, end: Swift.max(start, end))
            let during = beats.filter { $0.t >= start && $0.t < end }.map(\.value)
            return WorkoutSplit(
                meters: meters,
                duration: active.compactMap { $0.intersection(with: window)?.duration }.reduce(0, +),
                heartRate: during.isEmpty ? nil : during.reduce(0, +) / Double(during.count))
        }

        var out: [WorkoutSplit] = [], start = sample.start, covered = 0.0
        for (index, point) in points.enumerated() {
            // A reading covers the time to the next one; a pause in between is
            // taken out of the split's time again.
            let next = index + 1 < points.count ? points[index + 1].t : sample.end
            var used = 0.0
            while covered + point.value - used >= length {
                used += length - covered
                let end = point.t.addingTimeInterval(next.timeIntervalSince(point.t) * used / point.value)
                out.append(split(from: start, to: end, meters: length))
                start = end
                covered = 0
            }
            covered += point.value - used
        }
        // A few steps past the last full one are no split.
        if covered > 0.02 * length { out.append(split(from: start, to: sample.end, meters: covered)) }
        return out
    }

    /// The time in each zone, a reading standing for the time to the next one
    /// (a minute at most) without the pauses. `limits` are the zones' upper ends.
    public func zones(limits: [Double]) -> [WorkoutZone] {
        let beats = points(Self.heartRateType).filter { $0.t >= sample.start && $0.t < sample.end }
        guard beats.count > 1, !limits.isEmpty else { return [] }
        let active = activeIntervals
        var time = [TimeInterval](repeating: 0, count: limits.count + 1)
        for (index, beat) in beats.enumerated() {
            let next = index + 1 < beats.count ? beats[index + 1].t : sample.end
            let end = Swift.min(next, beat.t.addingTimeInterval(60))
            guard end > beat.t else { continue }
            let window = DateInterval(start: beat.t, end: end)
            let zone = limits.firstIndex { beat.value < $0 } ?? limits.count
            time[zone] += active.compactMap { $0.intersection(with: window)?.duration }.reduce(0, +)
        }
        return time.enumerated().map { index, duration in
            WorkoutZone(
                lower: index > 0 ? limits[index - 1] : nil, upper: index < limits.count ? limits[index] : nil,
                duration: duration)
        }
    }
}

extension [SeriesPoint] {
    /// Few enough steps for a phone's chart, none where nothing was recorded.
    public func spans(_ count: Int, from start: Date, to end: Date) -> [ReadingSpan] {
        let step = end.timeIntervalSince(start) / Double(count)
        guard step > 0 else { return [] }
        return Dictionary(grouping: filter { $0.t >= start && $0.t < end }) { Int($0.t.timeIntervalSince(start) / step) }
            .sorted { $0.key < $1.key }
            .map { index, points in
                let values = points.map(\.value)
                return ReadingSpan(
                    t: start.addingTimeInterval((Double(index) + 0.5) * step), low: values.min() ?? 0, high: values.max() ?? 0)
            }
    }
}

extension HealthExplorer {
    /// What only a workout's page shows, and no file or sync holds: the heart
    /// rate after it ended, and the time in the person's heart rate zones.
    /// Neither failing keeps the page from opening.
    func addPageDetails(to contents: inout WorkoutContents, of workout: HKWorkout) async {
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        let after = try? await readings(
            HKQuantityType(.heartRate), as: HKQuantitySample.self,
            from: workout.endDate, to: workout.endDate.addingTimeInterval(WorkoutContents.recoveryTime))
        contents.recovery = (after ?? []).map { SeriesPoint(t: $0.startDate, value: $0.quantity.doubleValue(for: perMinute)) }
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            let type = HKQuantityType(.heartRate)
            func beats(_ quantity: HKQuantity?) -> Double? { quantity?.doubleValue(for: perMinute) }
            if let group = workout.zoneGroupsByType?[type] {
                contents.zones = group.zoneDurations.map {
                    WorkoutZone(lower: beats($0.zone.minimum), upper: beats($0.zone.maximum), duration: $0.duration)
                }
            } else if let own = try? await healthStore.preferredWorkoutZoneConfiguration(for: type) {
                // Recorded before iOS 27 kept them: the person's zones of today,
                // as Apple's Fitness app does.
                contents.zones = contents.zones(limits: own.zones.compactMap { beats($0.maximum) }.sorted())
            }
        }
        #endif
    }
}

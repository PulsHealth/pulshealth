import Foundation
import HealthKit

/// One sleep, dated by the day it ended on, by the server's rule
/// (`server/api/sleep.go`): a gap over three hours starts another, and the
/// stages are those of the one source that recorded the most sleep, so a
/// night two devices saw is never counted twice. Unlike the server, stages one
/// source wrote over each other are counted once too.
public struct SleepNight: Sendable, Equatable {
    public enum Stage: String, CaseIterable, Sendable {
        case deep, core, rem, unspecified, awake
    }

    /// Local midnight of the day the person woke up.
    public var day: Date
    public var start: Date
    public var end: Date
    /// The most any one source recorded in bed.
    public var inBed: TimeInterval
    public var stages: [Stage: TimeInterval]

    public var asleep: TimeInterval {
        stages.reduce(0) { $0 + ($1.key == .awake ? 0 : $1.value) }
    }

    public init(day: Date, start: Date, end: Date, inBed: TimeInterval, stages: [Stage: TimeInterval]) {
        self.day = day
        self.start = start
        self.end = end
        self.inBed = inBed
        self.stages = stages
    }

    /// One HealthKit interval; a nil stage is time in bed.
    struct Segment {
        var start: Date
        var end: Date
        var stage: Stage?
        var source: String
    }

    static let gap: TimeInterval = 3 * 3_600

    static func nights(from segments: [Segment], calendar: Calendar) -> [SleepNight] {
        var groups: [[Segment]] = []
        var end = Date.distantPast
        for segment in segments.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
            if groups.isEmpty || segment.start.timeIntervalSince(end) > gap {
                groups.append([])
                end = segment.end
            }
            groups[groups.count - 1].append(segment)
            end = max(end, segment.end)
        }
        return groups.map { night($0, calendar: calendar) }
    }

    private static func night(_ segments: [Segment], calendar: Calendar) -> SleepNight {
        let start = segments.map(\.start).min() ?? .distantPast
        let end = segments.map(\.end).max() ?? .distantPast
        var best = SleepNight(day: calendar.startOfDay(for: end), start: start, end: end, inBed: 0, stages: [:])
        // By name, so that a tie always goes the same way.
        for (_, own) in Dictionary(grouping: segments, by: \.source).sorted(by: { $0.key < $1.key }) {
            best.inBed = max(best.inBed, merged(own.filter { $0.stage == nil }).values.reduce(0, +))
            var candidate = best
            candidate.stages = [:]
            for (stage, seconds) in merged(own.filter { $0.stage != nil }) {
                if let stage { candidate.stages[stage] = seconds }
            }
            if best.stages.isEmpty || (candidate.asleep, candidate.staged) > (best.asleep, best.staged) {
                best.stages = candidate.stages
            }
        }
        return best
    }

    /// Prefers a Watch's stages to an app's plain "asleep" of the same length.
    private var staged: TimeInterval { asleep - (stages[.unspecified] ?? 0) }

    /// Seconds per stage with every instant counted once. Where one source's
    /// stages overlap, the more specific one has it: an app may write a whole
    /// night as asleep and the time awake on top.
    private static func merged(_ segments: [Segment]) -> [Stage?: TimeInterval] {
        let order: [Stage?] = [.deep, .rem, .core, .awake, .unspecified, nil]
        let edges = Set(segments.flatMap { [$0.start, $0.end] }).sorted()
        var result: [Stage?: TimeInterval] = [:]
        for (from, to) in zip(edges, edges.dropFirst()) {
            let present = segments.filter { $0.start <= from && $0.end >= to }.map(\.stage)
            if let stage = order.first(where: present.contains) {
                result[stage, default: 0] += to.timeIntervalSince(from)
            }
        }
        return result
    }
}

extension HealthExplorer {
    /// The nights that ended on or after `from`'s day, oldest first.
    public func sleepNights(
        from: Date, to: Date = Date(), calendar: Calendar = .current
    ) async throws -> [SleepNight] {
        let first = calendar.startOfDay(for: from)
        // Read from earlier, so that the first night is whole.
        let samples = try await readings(
            HKCategoryType(.sleepAnalysis), as: HKCategorySample.self,
            from: first.addingTimeInterval(-36 * 3_600), to: to)
        let segments = samples.compactMap { sample -> SleepNight.Segment? in
            let stage: SleepNight.Stage?
            switch HKCategoryValueSleepAnalysis(rawValue: sample.value) {
            case .inBed: stage = nil
            case .asleepUnspecified: stage = .unspecified
            case .awake: stage = .awake
            case .asleepCore: stage = .core
            case .asleepDeep: stage = .deep
            case .asleepREM: stage = .rem
            default: return nil
            }
            return SleepNight.Segment(
                start: sample.startDate, end: sample.endDate, stage: stage,
                source: sample.sourceRevision.source.bundleIdentifier)
        }
        return SleepNight.nights(from: segments, calendar: calendar).filter { $0.day >= first }
    }
}

import Foundation
import Testing
@testable import PulsHealthSync

@Suite struct WorkoutAnalysisTests {
    private static let start = Date(timeIntervalSince1970: 1_750_000_000)
    private static let heartRate = "HKQuantityTypeIdentifierHeartRate"
    private static let distance = "HKQuantityTypeIdentifierDistanceWalkingRunning"

    private static func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    private static func workout(
        seconds: Double, duration: Double? = nil, meters: Double? = nil, events: [WorkoutEvent]? = nil,
        distances: [(Double, Double)] = [], beats: [(Double, Double)] = []
    ) -> WorkoutContents {
        func series(_ type: String, _ values: [(Double, Double)]) -> WorkoutSeriesPayload {
            WorkoutSeriesPayload(workoutUUID: UUID(), type: type, points: values.map { SeriesPoint(t: at($0.0), value: $0.1) })
        }
        return WorkoutContents(
            sample: SyncSample(
                uuid: UUID(), type: HealthTypeCatalog.workoutIdentifier, kind: .workout, start: start, end: at(seconds),
                workout: WorkoutDetail(
                    activityType: "running", duration: duration ?? seconds, totalDistanceMeters: meters, events: events)),
            series: [series(distance, distances), series(heartRate, beats)])
    }

    /// 25 m every ten seconds for 1,000 s: 2,500 m.
    private static let steady = (0..<100).map { (Double($0) * 10, 25.0) }

    @Test func splitsAreCutAtEachKilometer() {
        let splits = Self.workout(
            seconds: 1_000, meters: 2_500, distances: Self.steady, beats: [(100, 120), (300, 140), (500, 160)]
        ).splits(every: 1_000)
        #expect(splits.map(\.meters) == [1_000, 1_000, 500])
        #expect(splits.map { $0.duration.rounded() } == [400, 400, 200])
        #expect(splits.map(\.heartRate) == [130, 160, nil])
    }

    @Test func aPauseIsNoPartOfASplit() {
        let paused = Self.steady.map { ($0.0 >= 200 ? $0.0 + 60 : $0.0, $0.1) }
        let events = [WorkoutEvent(type: "pause", start: Self.at(200)), WorkoutEvent(type: "resume", start: Self.at(260))]
        let splits = Self.workout(
            seconds: 1_060, duration: 1_000, meters: 2_500, events: events, distances: paused).splits(every: 1_000)
        #expect(splits.map { $0.duration.rounded() } == [400, 400, 200])
    }

    @Test func theWatchsOwnPausesCountWhenTheDurationSaysSo() {
        let events = [
            WorkoutEvent(type: "motionPaused", start: Self.at(200)), WorkoutEvent(type: "motionResumed", start: Self.at(260)),
        ]
        func active(_ duration: Double) -> Double {
            Self.workout(seconds: 1_060, duration: duration, events: events).activeIntervals.map(\.duration).reduce(0, +)
        }
        #expect(active(1_000) == 1_000)
        #expect(active(1_060) == 1_060)
    }

    @Test func noSplitsAreMadeUp() {
        // One distance for the whole workout, and pieces that miss half of it.
        #expect(Self.workout(seconds: 1_000, meters: 2_500, distances: [(0, 2_500)]).splits(every: 1_000).isEmpty)
        #expect(Self.workout(seconds: 1_000, meters: 5_000, distances: Self.steady).splits(every: 1_000).isEmpty)
        #expect(Self.workout(seconds: 1_000).splits(every: 1_000).isEmpty)
    }

    @Test func aReadingCountsForItsZoneUntilTheNextOne() {
        let zones = Self.workout(seconds: 100, beats: [(0, 100), (30, 130), (50, 129.9), (90, 170)]).zones(limits: [130, 150])
        #expect(zones.map(\.duration) == [70, 20, 10])
        #expect(zones.map(\.lower) == [nil, 130, 150])
        #expect(zones.map(\.upper) == [130, 150, nil])
        // A gap in the readings is nobody's zone past a minute.
        #expect(Self.workout(seconds: 600, beats: [(0, 100), (500, 100)]).zones(limits: [130]).map(\.duration) == [120, 0])
    }

    @Test func spansKeepTheLowestAndHighestReading() {
        let points = [(1.0, 90.0), (2, 110), (55, 100), (100, 1)].map { SeriesPoint(t: Self.at($0.0), value: $0.1) }
        let spans = points.spans(10, from: Self.start, to: Self.at(100))
        #expect(spans == [
            ReadingSpan(t: Self.at(5), low: 90, high: 110), ReadingSpan(t: Self.at(55), low: 100, high: 100),
        ])
    }
}

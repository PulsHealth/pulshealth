import XCTest
@testable import PulsHealthSync

final class SleepNightTests: XCTestCase {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()
    private var midnight: Date { calendar.date(from: DateComponents(year: 2026, month: 3, day: 10))! }

    /// Hours from midnight; negative is the evening before.
    private func segment(_ from: Double, _ to: Double, _ stage: SleepNight.Stage?, _ source: String = "watch") -> SleepNight.Segment {
        .init(
            start: midnight.addingTimeInterval(from * 3_600), end: midnight.addingTimeInterval(to * 3_600),
            stage: stage, source: source)
    }

    private func nights(_ segments: [SleepNight.Segment]) -> [SleepNight] {
        SleepNight.nights(from: segments, calendar: calendar)
    }

    func testANightBelongsToTheDayItEndsOn() {
        let result = nights([segment(-2, 3, .core), segment(3, 4, .awake), segment(4, 6, .deep)])
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].day, midnight)
        XCTAssertEqual(result[0].asleep, 7 * 3_600)
        XCTAssertEqual(result[0].stages[.awake], 3_600)
    }

    func testTwoSourcesOfOneNightAreNotAddedUp() {
        let result = nights([
            segment(0, 7, .core), segment(-1, 7, nil, "phone"), segment(0, 6, .unspecified, "phone"),
        ])
        XCTAssertEqual(result[0].asleep, 7 * 3_600)
        XCTAssertNil(result[0].stages[.unspecified])
        XCTAssertEqual(result[0].inBed, 8 * 3_600)
    }

    func testEqualSleepPrefersTheSourceWithStages() {
        let result = nights([segment(0, 6, .unspecified, "app"), segment(0, 6, .core)])
        XCTAssertEqual(result[0].stages, [.core: 6 * 3_600])
    }

    func testOneSourcesOverlappingStagesCountOnce() {
        let result = nights([segment(0, 8, .unspecified), segment(2, 3, .awake), segment(1, 5, .unspecified)])
        XCTAssertEqual(result[0].asleep, 7 * 3_600)
        XCTAssertEqual(result[0].stages[.awake], 3_600)
    }

    func testAnAfternoonNapIsItsOwn() {
        let result = nights([segment(-1, 6, .core), segment(14, 15, .core)])
        XCTAssertEqual(result.map(\.day), [midnight, midnight])
        XCTAssertEqual(result.map(\.asleep), [7 * 3_600, 3_600])
    }
}

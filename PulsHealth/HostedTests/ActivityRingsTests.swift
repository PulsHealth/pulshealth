import PulsHealthSync
import XCTest
@testable import PulsHealth

final class ActivityRingsTests: XCTestCase {
    private let calendar = Calendar.current
    private let now = Date()

    private func row(
        daysAgo: Int, move: Double, goal: Double? = 500, exercise: Double? = nil, stand: Double? = nil
    ) -> ActivitySummaryRow {
        let day = calendar.date(byAdding: .day, value: -daysAgo, to: now) ?? now
        return ActivitySummaryRow(
            date: calendar.startOfDay(for: day), moveKcal: move, moveGoalKcal: goal,
            exerciseMin: exercise, exerciseGoalMin: 30, standHours: stand, standGoalHours: 12, moveMode: 0)
    }

    func testTodayCountsOnlyOnceItsGoalIsMet() {
        let past = [row(daysAgo: 2, move: 500), row(daysAgo: 1, move: 300)]
        let open = RingStats(past + [row(daysAgo: 0, move: 100)], metric: .move, now: now)
        XCTAssertEqual(open.met, 1)
        XCTAssertEqual(open.days, 2)
        XCTAssertEqual(open.average, 400, "Today is not over, so it does not lower the average")
        let closed = RingStats(past + [row(daysAgo: 0, move: 510)], metric: .move, now: now)
        XCTAssertEqual(closed.met, 2)
        XCTAssertEqual(closed.days, 3)
    }

    func testADayWithoutAGoalIsNeitherMetNorMissed() {
        for goal in [nil, 0.0] {
            let stats = RingStats([row(daysAgo: 1, move: 300, goal: goal)], metric: .move, now: now)
            XCTAssertEqual(stats.days, 0)
        }
    }

    func testMoveMinutesReplaceCalories() {
        let row = ActivitySummaryRow(
            date: now, moveKcal: 0, moveGoalKcal: 0, moveMode: 1, moveTimeMin: 45, moveTimeGoalMin: 40)
        XCTAssertEqual(RingMetric.move.value(row), 45)
        XCTAssertEqual(RingMetric.move.unit(row), "min")
        XCTAssertTrue(RingMetric.move.isMet(row))
    }

    func testOnlyMoveIsShownWithoutAWatch() {
        XCTAssertEqual(RingMetric.recorded(in: [row(daysAgo: 1, move: 300, exercise: 0, stand: 0)]), [.move])
        XCTAssertEqual(
            RingMetric.recorded(in: [row(daysAgo: 1, move: 300, exercise: 12, stand: 9)]), RingMetric.allCases)
    }
}

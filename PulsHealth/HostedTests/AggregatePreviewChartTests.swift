import PulsHealthSync
import XCTest
@testable import PulsHealth

@MainActor
final class AggregatePreviewChartTests: XCTestCase {
    /// A line through one value draws nothing at all.
    func testAValueOnItsOwnIsMarked() {
        XCTAssertTrue(marks(1, of: 30))
        XCTAssertTrue(marks(1, of: 1))
    }

    func testOccasionalValuesAreMarkedAndDailyOnesAreNot() {
        XCTAssertTrue(marks(19, of: 365))
        XCTAssertTrue(marks(15, of: 30))
        XCTAssertFalse(marks(28, of: 30))
        XCTAssertFalse(marks(150, of: 365), "Dots this close together would hide the line")
        XCTAssertFalse(marks(0, of: 30))
    }

    private func marks(_ count: Int, of total: Int) -> Bool {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        return AggregatePreviewChart.marksEachValue(in: (0..<total).map { index in
            HealthExplorer.AggregateBucket(
                start: start.addingTimeInterval(Double(index) * 86_400),
                end: start.addingTimeInterval(Double(index + 1) * 86_400),
                value: index < count ? 80 : nil, unit: "kg")
        })
    }
}

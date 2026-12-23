import XCTest
@testable import PulsHealthSync

final class BloodPressureReadingTests: XCTestCase {
    func testPairsTheTwoNumbersOfOneReading() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        func part(_ offset: Double, _ source: String, _ value: Double) -> BloodPressureReading.Part {
            .init(date: now.addingTimeInterval(offset), source: source, value: value)
        }
        let result = BloodPressureReading.paired(
            systolic: [part(0, "cuff", 120), part(0, "app", 130), part(60, "cuff", 118)],
            diastolic: [part(0, "app", 85), part(0, "cuff", 80), part(90, "cuff", 70)])
        XCTAssertEqual(result, [
            BloodPressureReading(date: now, systolic: 120, diastolic: 80),
            BloodPressureReading(date: now, systolic: 130, diastolic: 85),
        ], "Paired by time and source; a number without its partner is left out")
    }
}

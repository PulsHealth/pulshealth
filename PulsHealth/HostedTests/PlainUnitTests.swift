import PulsHealthSync
import XCTest
@testable import PulsHealth

final class PlainUnitTests: XCTestCase {
    private func plainUnit(_ identifier: String) throws -> String? {
        try XCTUnwrap(HealthTypeCatalog.descriptor(for: identifier)).plainUnit
    }

    func testUnitsReadAsPeopleSayThem() throws {
        XCTAssertEqual(try plainUnit("HKQuantityTypeIdentifierHeartRate"), "bpm")
        XCTAssertEqual(try plainUnit("HKQuantityTypeIdentifierRespiratoryRate"), "per min")
        XCTAssertEqual(try plainUnit("HKQuantityTypeIdentifierBodyTemperature"), "°C")
        XCTAssertNil(try plainUnit("HKQuantityTypeIdentifierStepCount"))
        XCTAssertEqual(try plainUnit("HKQuantityTypeIdentifierPhysicalEffort"), "MET")
    }

    /// HealthKit stores 97% as 0.97; the page must not say "0.97 %".
    func testPercentagesAreShownOutOfAHundred() throws {
        func factor(_ id: String) throws -> Double {
            try XCTUnwrap(HealthTypeCatalog.descriptor(for: id)).displayFactor
        }
        XCTAssertEqual(try factor("HKQuantityTypeIdentifierOxygenSaturation"), 100)
        XCTAssertEqual(try factor("HKQuantityTypeIdentifierHeartRate"), 1)
    }

    /// The display name never changes what is sent.
    func testTheCanonicalUnitStays() {
        XCTAssertEqual(HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierHeartRate")?.unitString, "count/min")
    }
}

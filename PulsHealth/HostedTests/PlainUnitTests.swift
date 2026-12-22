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
    }

    /// The display name never changes what is sent.
    func testTheCanonicalUnitStays() {
        XCTAssertEqual(HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierHeartRate")?.unitString, "count/min")
    }
}

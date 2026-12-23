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

    private func shown(_ name: String, _ value: Double, _ system: Locale.MeasurementSystem) throws -> String {
        let unit = try XCTUnwrap(HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifier" + name))
            .displayUnit(for: system)
        return formatValue(unit.value(value)) + " " + (unit.label ?? "")
    }

    /// HealthKit stores 97% as 0.97; the page must not say "0.97 %".
    func testPercentagesAreShownOutOfAHundred() throws {
        XCTAssertEqual(try shown("OxygenSaturation", 0.97, .metric), "97 %")
        XCTAssertEqual(try shown("OxygenSaturation", 0.97, .us), "97 %")
    }

    func testMeasurementsFollowTheRegion() throws {
        XCTAssertEqual(try shown("DistanceWalkingRunning", 1_609.344, .us), "1 mi")
        XCTAssertEqual(try shown("DistanceWalkingRunning", 1_609.344, .uk), "1 mi")
        XCTAssertEqual(try shown("DistanceWalkingRunning", 5_000, .metric), "5 km")
        XCTAssertEqual(try shown("WalkingSpeed", 1, .metric), "3.6 km/h")
        XCTAssertEqual(try shown("BodyMass", 45.359237, .us), "100 lb")
        XCTAssertEqual(try shown("BodyMass", 80, .uk), "80 kg")
        XCTAssertEqual(try shown("BodyTemperature", 37, .us), "98.6 °F")
        XCTAssertEqual(try shown("WaistCircumference", 0.83, .metric), "83 cm")
        XCTAssertEqual(try shown("HeartRate", 60, .us), "60 bpm")
        for sport in ["Wheelchair", "Rowing", "PaddleSports", "SkatingSports", "CrossCountrySkiing", "DownhillSnowSports"] {
            XCTAssertEqual(try shown("Distance" + sport, 1_609.344, .us), "1 mi", sport)
            XCTAssertEqual(try shown("Distance" + sport, 5_000, .metric), "5 km", sport)
        }
        XCTAssertEqual(try shown("UnderwaterDepth", 3.048, .us), "10 ft")
    }

    /// A longer large title is cut off on iPhone.
    func testPageTitlesFit() {
        for type in HealthTypeCatalog.definitions {
            XCTAssertLessThanOrEqual(type.pageTitle.count, 22, type.pageTitle)
        }
    }

    /// The display name never changes what is sent.
    func testTheCanonicalUnitStays() {
        XCTAssertEqual(HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierHeartRate")?.unitString, "count/min")
    }
}

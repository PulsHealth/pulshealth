import PulsHealthSync
import UIKit
import XCTest
@testable import PulsHealth

/// Which titles take a second line, on the widths of an iPhone SE and an
/// iPhone 17.
@MainActor
final class WrappingTitleTests: XCTestCase {
    private let narrow: CGFloat = 375, regular: CGFloat = 402

    func testATitleThatFitsStaysOnOneLine() {
        XCTAssertFalse(WrappingTitle.isLong("Heart Rate", width: narrow))
        XCTAssertFalse(WrappingTitle.isLong("Heart Rate", width: regular))
    }

    func testALongTitleTakesASecondLine() {
        XCTAssertTrue(WrappingTitle.isLong("Walking + Running Distance", width: narrow))
        XCTAssertTrue(WrappingTitle.isLong("Walking + Running Distance", width: regular))
        XCTAssertFalse(WrappingTitle.isLong("Walking + Running Distance", width: 1024))
    }

    /// Before the page knows its width, the title is iOS's own.
    func testAnUnknownWidthChangesNothing() {
        XCTAssertFalse(WrappingTitle.isLong("Walking + Running Distance", width: 0))
    }

    func testAPercentSignStaysWithItsWord() {
        XCTAssertEqual(WrappingTitle.shown("Walking Asymmetry %"), "Walking Asymmetry\u{00A0}%")
        XCTAssertEqual(WrappingTitle.shown("Asimetría al caminar (%)"), "Asimetría al caminar\u{00A0}(%)")
        for title in ["Heart Rate", "Blood Pressure (Systolic)", "%", ""] { XCTAssertEqual(WrappingTitle.shown(title), title) }
        XCTAssertEqual(HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierWalkingAsymmetryPercentage")?.localizedName, "Walking Asymmetry %")
    }
}

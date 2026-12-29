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

    /// iOS squeezes these onto one line, as its own titles show on both iPhones.
    func testATitleThatFitsWhenSqueezedStaysOnOneLine() {
        for title in ["Irregular Rhythm Events", "Chest Tightness or Pain"] {
            XCTAssertFalse(WrappingTitle.isLong(title, width: regular), title)
        }
        for title in ["Pregnancy Test Result", "Running Stride Length", "Toothbrushing Events", "Electrodermal Activity"] {
            XCTAssertFalse(WrappingTitle.isLong(title, width: narrow), title)
        }
        // And these it cut off.
        XCTAssertTrue(WrappingTitle.isLong("Basal Body Temperature", width: regular))
        XCTAssertTrue(WrappingTitle.isLong("Blood Alcohol Content", width: narrow))
    }

    func testALongTitleTakesASecondLine() {
        XCTAssertTrue(WrappingTitle.isLong("Walking + Running Distance", width: narrow))
        XCTAssertTrue(WrappingTitle.isLong("Walking + Running Distance", width: regular))
        XCTAssertFalse(WrappingTitle.isLong("Walking + Running Distance", width: 1024))
    }

    /// A Pro Max has wider margins, so iOS cuts these off there.
    func testALargeIPhoneHasWiderMargins() {
        XCTAssertTrue(WrappingTitle.isLong("Low Cardio Fitness Events", width: 440))
        XCTAssertTrue(WrappingTitle.isLong("Wrist Temperature (Sleep)", width: 440))
        XCTAssertFalse(WrappingTitle.isLong("Loud Headphone Events", width: 440))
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

    func testANumberStaysWithItsUnit() {
        XCTAssertEqual(WrappingTitle.shown("Forciertes Ausatemvolumen (1 Sek.)"), "Forciertes Ausatemvolumen (1\u{00A0}Sek.)")
        XCTAssertEqual(WrappingTitle.shown("Восстановление пульса (1 мин)"), "Восстановление пульса (1\u{00A0}мин)")
        XCTAssertEqual(WrappingTitle.shown("Riboflavin (Vitamin B2)"), "Riboflavin (Vitamin B2)")
    }

    /// Only a word that no line can hold is broken, by the rules of the language
    /// on screen, and the name itself never has a hyphen that wasn't there.
    func testAWordTooWideForALineIsHyphenated() {
        func drawn(_ title: String, _ language: String, _ width: CGFloat) -> String {
            WrappingTitle.shown(title, width: width, language: language).replacingOccurrences(of: "-\n", with: "|")
        }
        XCTAssertEqual(drawn("Stimmungsschwankungen", "de", narrow), "Stimmungs|schwankungen")
        XCTAssertEqual(drawn("Stemmingswisselingen", "nl", narrow), "Stemmings|wisselingen")
        XCTAssertEqual(drawn("Afstand wintersportafdalingen", "nl", narrow), "Afstand wintersport|afdalingen")
        XCTAssertEqual(drawn("Afstand wintersportafdalingen", "nl", regular), "Afstand wintersportafdalingen", "it fits there")
        // Between the parts of the word, where iOS would choose another place.
        XCTAssertEqual(drawn("Radfahrgeschwindigkeit", "de", narrow), "Radfahr|geschwindigkeit")
        XCTAssertEqual(drawn("Schwangerschaftsblutung", "de", narrow), "Schwangerschafts|blutung")
        XCTAssertEqual(drawn("Полиненасыщенные жиры", "ru", narrow), "Поли|ненасыщенные жиры")
        XCTAssertEqual(drawn("Низкая кардиовыносливость", "ru", narrow), "Низкая кардио|выносливость")
        XCTAssertEqual(drawn("Radfahrgeschwindigkeit", "de", 1000), "Radfahrgeschwindigkeit", "it fits there")
        XCTAssertEqual(drawn("Sechs-Minuten-Gehstrecke", "de", narrow), "Sechs-Minuten-Gehstrecke", "it has hyphens of its own")
        XCTAssertEqual(drawn("Electrodermalactivitymeasurement", "en", narrow), "Electrodermalactivitymeasurement")
        for language in AppLanguage.available {
            for descriptor in HealthTypeCatalog.definitions {
                for title in [descriptor.localizedName, descriptor.pageTitle] {
                    XCTAssertFalse(title.contains("\n"))
                    XCTAssertEqual(
                        WrappingTitle.shown(title, width: narrow, language: language).replacingOccurrences(of: "-\n", with: ""),
                        WrappingTitle.shown(title))
                }
            }
        }
    }
}

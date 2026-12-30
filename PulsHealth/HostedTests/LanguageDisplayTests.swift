import XCTest
import PulsHealthSync
@testable import PulsHealth

/// How times, dates and numbers look in each language of the app.
@MainActor
final class LanguageDisplayTests: XCTestCase {
    // Read in `setUp`: a `static let` would be read in `tearDown`, after a test chose.
    private var before: String?

    override func setUp() async throws { before = AppLanguage.choice }

    override func tearDown() async throws { AppLanguage.choose(before) }

    func testATimeAgoIsSaidInWordsInEveryLanguage() {
        XCTAssertEqual(AppLanguage.available.count, 17)
        for language in AppLanguage.available {
            AppLanguage.choose(language)
            for distance: TimeInterval in [-1_800, -7_300, -259_500, 18_500] {
                let text = Date().addingTimeInterval(distance).relativeString
                XCTAssertNil(text.rangeOfCharacter(from: ["-", "+", "−"]), "\(language): \(text)")
            }
        }
        AppLanguage.choose("fr")
        XCTAssertTrue(Date().addingTimeInterval(-1_800).relativeString.hasPrefix("il y a 30"))
        AppLanguage.choose("ru")
        XCTAssertTrue(Date().addingTimeInterval(-1_800).relativeString.hasSuffix("назад"))
        AppLanguage.choose("en")
        XCTAssertEqual(Date().addingTimeInterval(-1_800).relativeString, "30m ago", "the others stay as short as they were")
    }

    /// Fewer dates only where a day and its month are long.
    func testOnlyLongDatesMakeAChartShowFewerOfThem() {
        for language in AppLanguage.available where language != "ar" {
            let region = Locale.Language(identifier: language).maximalIdentifier
            XCTAssertFalse(ChartDates.areWide(in: Locale(identifier: region), calendar: Calendar(identifier: .gregorian)), language)
        }
        XCTAssertTrue(ChartDates.areWide(in: Locale(identifier: "ar_SA"), calendar: Calendar(identifier: .islamicUmmAlQura)))
    }
}

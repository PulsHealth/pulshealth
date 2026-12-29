import XCTest
import PulsHealthSync
@testable import PulsHealth

/// How times, dates and numbers look in each language of the app.
@MainActor
final class LanguageDisplayTests: XCTestCase {
    private static let before = AppLanguage.choice

    override func tearDown() async throws { AppLanguage.choose(Self.before) }

    func testATimeAgoIsSaidInWordsInEveryLanguage() {
        XCTAssertEqual(AppLanguage.available.count, 17)
        for language in AppLanguage.available {
            AppLanguage.choose(language)
            for distance in [-1_800.0, -7_300, -3 * 86_500, 5 * 3_700] {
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
}

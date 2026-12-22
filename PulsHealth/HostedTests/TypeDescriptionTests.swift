import PulsHealthSync
import XCTest
@testable import PulsHealth

final class TypeDescriptionTests: XCTestCase {
    /// `definitions`, not `all`: a type this runtime lacks needs words too.
    func testEveryCatalogTypeHasAShortDescription() {
        let catalog = Set(HealthTypeCatalog.definitions.map(\.identifier))
        XCTAssertEqual(catalog.subtracting(TypeDescriptions.all.keys), [], "No description")
        XCTAssertEqual(Set(TypeDescriptions.all.keys).subtracting(catalog), [], "Not in the catalog")
        for (identifier, text) in TypeDescriptions.all {
            XCTAssertLessThanOrEqual(text.count, 130, "\(identifier) is too long for the top of its page")
            XCTAssertTrue(text.hasSuffix("."), identifier)
        }
    }
}

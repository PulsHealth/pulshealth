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

    /// A symptom without an article still names its values rather than
    /// printing numbers, and every icon exists on this iOS.
    func testCategoryValuesHaveNamesAndIconsExist() {
        for type in HealthTypeCatalog.definitions where type.kind == .category {
            XCTAssertFalse(TypeKnowledge.article(for: type.identifier)?.categoryValues?.isEmpty ?? true, type.identifier)
        }
        for type in HealthTypeCatalog.definitions {
            XCTAssertNotNil(UIImage(systemName: type.symbol), "\(type.identifier): \(type.symbol)")
        }
    }

    /// Explore orders the groups itself, so a new one has to be added there.
    @MainActor func testEveryGroupIsListedOnce() {
        XCTAssertEqual(HealthTypeDescriptor.Group.inOrder.count, HealthTypeDescriptor.Group.allCases.count)
        XCTAssertEqual(Set(HealthTypeDescriptor.Group.inOrder), Set(HealthTypeDescriptor.Group.allCases))
    }
}

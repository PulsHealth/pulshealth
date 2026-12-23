import XCTest
@testable import PulsHealth

final class TypeKnowledgeNameTests: XCTestCase {
    func testNamesBecomeWords() {
        XCTAssertEqual(TypeKnowledge.humanize("functional_strength_training"), "Functional Strength Training")
        XCTAssertEqual(TypeKnowledge.humanize("hiit"), "HIIT")
        XCTAssertEqual(TypeKnowledge.humanize("running"), "Running")
        XCTAssertEqual(TypeKnowledge.humanize("asleepREM"), "Asleep REM")
    }
}

import XCTest
@testable import PulsHealthSync
@testable import PulsHealth

@MainActor
final class SavedExportTests: XCTestCase {
    private let steps = "HKQuantityTypeIdentifierStepCount"

    private func makeDefaults() throws -> UserDefaults {
        let suite = "SavedExportTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        return defaults
    }

    private func makeDraft(_ types: Set<String>) -> ExportDraft {
        var draft = ExportDraft()
        draft.types = types
        return draft
    }

    func testASavedExportSurvivesALaunchWithEverythingChosen() throws {
        let defaults = try makeDefaults()
        var draft = makeDraft([steps, HealthTypeCatalog.workoutIdentifier])
        draft.aggregates = [try XCTUnwrap(AggregateConfig.dailyDefault(for: steps))]
        draft.includeWorkoutRoutes = true
        draft.includeWorkoutFiles = true
        draft.range = .last90Days
        draft.format = .json
        draft.zipped = true
        draft.csvOptions.readableTypeNames = true
        ExportModel(defaults: defaults).save(draft, as: "Training")

        let next = ExportModel(defaults: defaults)
        XCTAssertEqual(next.saved.map(\.name), ["Training"])
        let kept = try XCTUnwrap(next.saved.first?.draft)
        XCTAssertEqual(kept.selection(), draft.selection())
        XCTAssertEqual(kept.range, .last90Days)
        XCTAssertEqual(kept.format, .json)
        XCTAssertTrue(kept.zipped)
        XCTAssertTrue(kept.csvOptions.readableTypeNames)
        XCTAssertTrue(next.draft.types.isEmpty, "A launch still starts with nothing chosen")
    }

    func testTheRangeEndsWhenTheExportRunsNotWhenItWasSaved() throws {
        let draft = makeDraft([steps])
        let later = Date().addingTimeInterval(400 * 86_400)
        let dates = draft.dates(now: later)
        XCTAssertNil(dates.end)
        XCTAssertGreaterThan(try XCTUnwrap(dates.start), later.addingTimeInterval(-32 * 86_400))
    }

    func testSavingUnderAKnownNameReplacesIt() throws {
        let export = ExportModel(defaults: try makeDefaults())
        export.save(makeDraft([steps]), as: "Daily")
        let id = export.saved.first?.id
        export.save(makeDraft([]), as: "Other")
        export.save(makeDraft([HealthTypeCatalog.workoutIdentifier]), as: "Daily")
        XCTAssertEqual(export.saved.map(\.name), ["Other", "Daily"])
        XCTAssertEqual(export.saved.last?.id, id)
        XCTAssertEqual(export.saved.last?.draft.types, [HealthTypeCatalog.workoutIdentifier])
    }

    func testEditingChangesTheSameOneAlsoWithANewName() throws {
        let export = ExportModel(defaults: try makeDefaults())
        export.save(makeDraft([steps]), as: "Steps")
        let first = try XCTUnwrap(export.saved.first)
        export.edit(first)
        XCTAssertEqual(export.draft.types, [steps])
        XCTAssertEqual(export.editing, first.id)
        export.draft.types.insert(HealthTypeCatalog.workoutIdentifier)
        export.save(export.draft, as: "Steps and workouts")
        XCTAssertEqual(export.saved.map(\.id), [first.id])
        XCTAssertEqual(export.saved.first?.name, "Steps and workouts")
        XCTAssertNil(export.editing)
    }

    func testDeletingIsKept() throws {
        let defaults = try makeDefaults()
        let export = ExportModel(defaults: defaults)
        export.save(makeDraft([steps]), as: "One")
        export.save(makeDraft([steps]), as: "Two")
        export.deleteSaved(try XCTUnwrap(export.saved.first { $0.name == "One" }).id)
        XCTAssertEqual(ExportModel(defaults: defaults).saved.map(\.name), ["Two"])
    }

    func testOneThatCannotBeReadLeavesTheOthers() throws {
        let defaults = try makeDefaults()
        ExportModel(defaults: defaults).save(makeDraft([steps]), as: "Good")
        let key = "export.saved"
        let data = try XCTUnwrap(defaults.data(forKey: key))
        var list = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        list.insert(["id": UUID().uuidString, "name": "From a later version", "draft": ["types": 1]], at: 0)
        defaults.set(try JSONSerialization.data(withJSONObject: list), forKey: key)
        XCTAssertEqual(ExportModel(defaults: defaults).saved.map(\.name), ["Good"])
    }

    /// Finishing the tab's own export clears the tab; a saved one must not.
    func testASavedRunLeavesTheTabAlone() throws {
        let export = ExportModel(defaults: try makeDefaults())
        export.draft.types = [steps]
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let result = ExportResult(
            format: .json, directory: directory, files: [], manifestURL: nil,
            rowCounts: [.workouts: 1], notRepresented: [:], unmappableSamples: [:],
            failures: [], warnings: [], totalBytes: 0, duration: 0)
        export.finish(.init(
            result: result, draft: makeDraft([HealthTypeCatalog.workoutIdentifier]), rangeLabel: "",
            wasBackgrounded: false, isSaved: true))
        XCTAssertEqual(export.draft.types, [steps])
        export.shareFinished(completed: true)
        XCTAssertEqual(export.draft.types, [steps])
    }
}

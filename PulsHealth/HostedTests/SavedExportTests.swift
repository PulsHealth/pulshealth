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
        draft.range = .last7Days
        draft.format = .json
        draft.zipped = true
        draft.csvOptions.readableTypeNames = true
        ExportModel(defaults: defaults).save(draft, as: "Training")

        let next = ExportModel(defaults: defaults)
        XCTAssertEqual(next.saved.map(\.name), ["Training"])
        let kept = try XCTUnwrap(next.saved.first?.draft)
        XCTAssertEqual(kept.selection(), draft.selection())
        XCTAssertEqual(kept.range, .last7Days)
        XCTAssertEqual(kept.format, .json)
        XCTAssertTrue(kept.zipped)
        XCTAssertTrue(kept.csvOptions.readableTypeNames)
        XCTAssertTrue(next.draft.types.isEmpty, "A launch still starts with nothing chosen")
    }

    func testANumberOfDaysCountsBackFromTheDayTheExportRuns() throws {
        var draft = makeDraft([steps])
        draft.customRange = true
        draft.customDays = 45
        let export = ExportModel(defaults: try makeDefaults())
        export.save(draft, as: "45 days")
        let kept = try XCTUnwrap(export.saved.first?.draft)
        XCTAssertEqual(kept.logRangeLabel(), "Last 45 days")
        let later = Date().addingTimeInterval(400 * 86_400)
        let dates = kept.dates(now: later)
        XCTAssertNil(dates.end)
        XCTAssertEqual(dates.start, Calendar.current.date(byAdding: .day, value: -45, to: Calendar.current.startOfDay(for: later)))
    }

    /// As builds before the number of days saved them.
    func testAnEarlierRangeKeepsItsDays() throws {
        func earlier(_ change: (inout [String: Any]) -> Void) throws -> ExportDraft {
            var saved = try XCTUnwrap(JSONSerialization.jsonObject(
                with: JSONEncoder.puls.encode(makeDraft([steps]))) as? [String: Any])
            saved["countsDays"] = nil
            saved["customDays"] = nil
            change(&saved)
            return try JSONDecoder.puls.decode(ExportDraft.self, from: JSONSerialization.data(withJSONObject: saved))
        }
        let now = Date(), today = Calendar.current.startOfDay(for: now)
        let ninety = try earlier { $0["range"] = "last90Days" }
        XCTAssertEqual(ninety.dates(now: now).start, Calendar.current.date(byAdding: .day, value: -90, to: today))
        XCTAssertEqual(ninety.logRangeLabel(), "Last 90 days")

        let dates = try earlier { $0["range"] = "last90Days"; $0["customRange"] = true }
        XCTAssertTrue(dates.customRange)
        XCTAssertFalse(dates.countsDays)
        XCTAssertEqual(dates.dates(now: now).start, Calendar.current.date(byAdding: .day, value: -30, to: today))

        let month = try earlier { _ in }
        XCTAssertFalse(month.customRange)
        XCTAssertEqual(month.range, .last30Days)
    }

    func testOnlyAWholeNumberOfDaysIsTaken() {
        XCTAssertEqual(DaysRow.number("14"), 14)
        XCTAssertEqual(DaysRow.number("٤٥"), 45)
        for text in ["", "0", "1.5", "-3", "two"] { XCTAssertNil(DaysRow.number(text), text) }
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

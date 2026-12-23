import XCTest
@testable import PulsHealthSync
@testable import PulsHealth

@MainActor
final class ExportOptionsTests: XCTestCase {
    func testTypeExportChoicesDefaultToRawAndKeepChangesLocalUntilAdded() throws {
        let id = "HKQuantityTypeIdentifierHeartRate"
        var export = ExportDraft()
        var choice = TypeSyncDraft(identifier: id, configuration: SyncConfiguration(enabledTypes: []))
        XCTAssertTrue(choice.raw)
        XCTAssertFalse(choice.includesAggregates)
        choice.raw = false
        choice.includesAggregates = true
        choice.aggregates = [try XCTUnwrap(AggregateConfig.dailyDefault(for: id))]
        XCTAssertTrue(export.types.isEmpty)
        XCTAssertTrue(export.aggregates.isEmpty, "Cancelling local choices must leave Export unchanged")
        choice.apply(to: &export)
        XCTAssertTrue(export.types.isEmpty)
        XCTAssertEqual(export.aggregates, choice.aggregates)
    }

    func testTypeExportChoicesCanSelectBothAndPreserveOtherTypes() throws {
        let id = "HKQuantityTypeIdentifierHeartRate"
        let steps = "HKQuantityTypeIdentifierStepCount"
        var export = ExportDraft()
        export.types = [steps]
        let other = try XCTUnwrap(AggregateConfig.dailyDefault(for: steps))
        export.aggregates = [other]
        var choice = TypeSyncDraft(identifier: id,
            configuration: SyncConfiguration(enabledTypes: export.types, aggregates: export.aggregates))
        choice.includesAggregates = true
        choice.aggregates = [try XCTUnwrap(AggregateConfig.dailyDefault(for: id))]
        choice.apply(to: &export)
        XCTAssertEqual(export.types, [steps, id])
        XCTAssertEqual(export.aggregates, [other] + choice.aggregates)
        choice.raw = false
        choice.apply(to: &export)
        XCTAssertEqual(export.types, [steps])
        XCTAssertEqual(export.aggregates, [other] + choice.aggregates)
    }

    func testDefaultDraftKeepsSimpleDatasetLayout() {
        let draft = ExportDraft()
        XCTAssertEqual(draft.range, .last30Days)
        XCTAssertTrue(draft.types.isEmpty)
        XCTAssertTrue(draft.aggregates.isEmpty)
        XCTAssertEqual(draft.selectedTypeCount, 0)
        XCTAssertEqual(draft.csvOptions.layout, .datasets)
        XCTAssertEqual(draft.csvOptions.dateFormat, .unixMilliseconds)
        XCTAssertFalse(draft.csvOptions.readableTypeNames)
        XCTAssertTrue(draft.csvOptions.includeRecordIDs)
        XCTAssertFalse(draft.csvOptions.includeSourceDetails)
        XCTAssertFalse(draft.csvOptions.includeMetadata)
        XCTAssertNil(draft.csvOptions.rowsPerFile)
    }

    func testFileOptionsAreRememberedAndTheSelectionIsNot() throws {
        let suite = "ExportOptionsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = ExportModel(defaults: defaults)
        first.draft.types = ["HKQuantityTypeIdentifierHeartRate"]
        first.draft.csvOptions.dateFormat = .dateTime
        first.draft.csvOptions.includeRecordIDs = false
        first.draft.zipped = true

        let next = ExportModel(defaults: defaults)
        XCTAssertEqual(next.draft.csvOptions, first.draft.csvOptions)
        XCTAssertTrue(next.draft.zipped)
        XCTAssertTrue(next.draft.types.isEmpty)

        next.draft.csvOptions.layout = .dailySummary
        let third = ExportModel(defaults: defaults)
        XCTAssertEqual(third.draft.csvOptions.layout, .datasets, "No aggregates are selected at launch")
        XCTAssertEqual(third.draft.csvOptions.dateFormat, .dateTime)

        defaults.set(Data("{}".utf8), forKey: "export.fileOptions")
        XCTAssertEqual(ExportModel(defaults: defaults).draft.csvOptions, ExportCSVOptions())
    }

    func testACompleteExportEmptiesTheSelectionAndAnIncompleteOneKeepsIt() throws {
        let suite = "ExportOptionsTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let export = ExportModel(defaults: defaults)
        export.draft.types = ["HKQuantityTypeIdentifierHeartRate"]
        export.draft.format = .json
        export.draft.zipped = true

        func finished(failures: [ExportIssue]) throws -> ExportModel.Finished {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = directory.appendingPathComponent("fixture.zip")
            try Data("synthetic".utf8).write(to: file)
            return ExportModel.Finished(
                result: ExportResult(
                    format: .json, directory: directory, files: [file], manifestURL: nil,
                    rowCounts: [.samples: 1], notRepresented: [:], unmappableSamples: [:],
                    failures: failures, warnings: [], totalBytes: 9, duration: 0),
                draft: export.draft, rangeLabel: "Last 30 days", wasBackgrounded: false)
        }

        let partial = try finished(failures: [ExportIssue(message: "One type unavailable")])
        export.finish(partial)
        XCTAssertEqual(export.draft.selectedTypeCount, 1, "Try Again needs the selection")
        export.discard()
        XCTAssertTrue(export.showsDraft)
        XCTAssertFalse(FileManager.default.fileExists(atPath: partial.result.files[0].path))

        let complete = try finished(failures: [])
        export.finish(complete)
        XCTAssertEqual(export.draft.selectedTypeCount, 0)
        XCTAssertEqual(complete.draft.selectedTypeCount, 1, "The details still say what was chosen")
        XCTAssertEqual(export.draft.format, .json)
        XCTAssertTrue(export.draft.zipped)
        // Adding a type from Explore starts the next export and keeps the files.
        export.include(type: "HKQuantityTypeIdentifierStepCount")
        XCTAssertEqual(export.draft.types, ["HKQuantityTypeIdentifierStepCount"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: complete.result.files[0].path))
        export.shareFinished(completed: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: complete.result.files[0].path))
    }

    func testCategoryLabelsUseBundledVocabularyAndKeepUnknownValuesUnknown() {
        let labels = TypeKnowledge.exportCategoryLabels
        XCTAssertEqual(labels["HKCategoryTypeIdentifierSleepAnalysis"]?[3], "asleepCore")
        XCTAssertNil(labels["HKCategoryTypeIdentifierSleepAnalysis"]?[999])
        for (identifier, values) in labels {
            for (value, name) in values {
                XCTAssertTrue(TypeKnowledge.article(for: identifier)?.categoryValues?.contains {
                    $0.value == value && $0.name == name
                } ?? false)
            }
        }
    }

    /// A server that is down keeps its backfill running for as long as it is
    /// tried again. That must not keep someone from making a file.
    func testOnlyABackfillThatIsGettingThroughHoldsUpAnExport() throws {
        let steps = try XCTUnwrap(HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierStepCount"))
        let heartRate = try XCTUnwrap(HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierHeartRate"))
        let sending = TypeSyncStatus(
            descriptor: steps, state: TypeSyncState(identifier: steps.id), activity: .backfilling)
        var failedState = TypeSyncState(identifier: heartRate.id)
        failedState.lastError = "Network error"
        let failed = TypeSyncStatus(descriptor: heartRate, state: failedState, activity: .failed)
        let computed = AggregateSyncState(configID: UUID())
        var failedAggregate = computed
        failedAggregate.lastError = "Network error"

        XCTAssertFalse(ServerModel.isFailing(statuses: [], aggregates: []))
        XCTAssertFalse(ServerModel.isFailing(statuses: [sending], aggregates: [computed]))
        XCTAssertTrue(ServerModel.isFailing(statuses: [sending, failed], aggregates: [computed]))
        XCTAssertTrue(ServerModel.isFailing(statuses: [sending], aggregates: [computed, failedAggregate]))
    }
}

import AppIntents
import PulsHealthSync
import UIKit

/// The Export tab as one action: raw samples, aggregates or both, with every
/// option of the tab. The sentence holds what everyone chooses; the rest is
/// behind Show More, and only where it has an effect.
struct ExportHealthDataIntent: ShortcutExportIntent {
    static let title: LocalizedStringResource = "Export Health Data"
    static let description = IntentDescription(
        "Creates files with the readings, totals and averages you choose from Apple Health.",
        categoryName: "Export", searchKeywords: ["CSV", "JSON", "Apple Health"], resultValueName: "Health Export")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @Parameter(title: "Raw Samples") var rawSamples: [RawSamplesEntity]?
    @Parameter(title: "Aggregates") var aggregates: [AggregateEntity]?
    @Parameter(title: "Date Range", default: .last7Days) var range: ShortcutRange
    @Parameter(title: "Start Date") var start: Date?
    @Parameter(title: "End Date") var end: Date?
    @Parameter(title: "File Format", default: .csv) var format: ShortcutFormat

    @Parameter(title: "Aggregate Interval", default: .day) var interval: ShortcutInterval
    @Parameter(title: "Aggregate Devices", default: .all) var devices: ShortcutDevices

    @Parameter(title: "Workout Routes", default: false) var workoutRoutes: Bool
    @Parameter(title: "Workout Heart Rate, Speed and Laps", default: false) var workoutDetails: Bool
    @Parameter(title: "One GPX File per Workout", default: false) var workoutFiles: Bool

    @Parameter(title: "Layout", default: .datasets) var layout: ShortcutLayout
    @Parameter(title: "Dates", default: .dateTime) var dateFormat: ShortcutDateFormat
    @Parameter(title: "Readable Type Names", default: true) var readableTypeNames: Bool
    @Parameter(title: "Record IDs", default: false) var recordIDs: Bool
    @Parameter(title: "Source and Device Details", default: false) var sourceDetails: Bool
    @Parameter(title: "Sample Metadata", default: false) var metadata: Bool
    @Parameter(title: "Split Large Tables", default: .off) var split: ShortcutSplit

    @Parameter(title: "Zip into One File", default: true) var zipped: Bool
    @Parameter(title: "Allow Incomplete Files", default: false) var allowsIncomplete: Bool
    @Parameter(title: "Open PulsHealth", default: false) var opensApp: Bool

    @Dependency private var app: AppModel

    // Written out, because iOS reads it without running it.
    static var parameterSummary: some ParameterSummary {
        When(\.$range, .equalTo, .custom) {
            When(\.$aggregates, .hasAnyValue) {
                When(\.$format, .equalTo, .csv) {
                    Summary("Export \(\.$rawSamples) and \(\.$aggregates), \(\.$range) from \(\.$start) to \(\.$end), as \(\.$format)") {
                        \.$interval
                        \.$devices
                        \.$workoutRoutes
                        \.$workoutDetails
                        \.$workoutFiles
                        \.$layout
                        \.$dateFormat
                        \.$readableTypeNames
                        \.$recordIDs
                        \.$sourceDetails
                        \.$metadata
                        \.$split
                        \.$zipped
                        \.$allowsIncomplete
                        \.$opensApp
                    }
                } otherwise: {
                    Summary("Export \(\.$rawSamples) and \(\.$aggregates), \(\.$range) from \(\.$start) to \(\.$end), as \(\.$format)") {
                        \.$interval
                        \.$devices
                        \.$workoutRoutes
                        \.$workoutDetails
                        \.$workoutFiles
                        \.$zipped
                        \.$allowsIncomplete
                        \.$opensApp
                    }
                }
            } otherwise: {
                When(\.$format, .equalTo, .csv) {
                    Summary("Export \(\.$rawSamples) and \(\.$aggregates), \(\.$range) from \(\.$start) to \(\.$end), as \(\.$format)") {
                        \.$workoutRoutes
                        \.$workoutDetails
                        \.$workoutFiles
                        \.$layout
                        \.$dateFormat
                        \.$readableTypeNames
                        \.$recordIDs
                        \.$sourceDetails
                        \.$metadata
                        \.$split
                        \.$zipped
                        \.$allowsIncomplete
                        \.$opensApp
                    }
                } otherwise: {
                    Summary("Export \(\.$rawSamples) and \(\.$aggregates), \(\.$range) from \(\.$start) to \(\.$end), as \(\.$format)") {
                        \.$workoutRoutes
                        \.$workoutDetails
                        \.$workoutFiles
                        \.$zipped
                        \.$allowsIncomplete
                        \.$opensApp
                    }
                }
            }
        } otherwise: {
            When(\.$aggregates, .hasAnyValue) {
                When(\.$format, .equalTo, .csv) {
                    Summary("Export \(\.$rawSamples) and \(\.$aggregates), \(\.$range), as \(\.$format)") {
                        \.$interval
                        \.$devices
                        \.$workoutRoutes
                        \.$workoutDetails
                        \.$workoutFiles
                        \.$layout
                        \.$dateFormat
                        \.$readableTypeNames
                        \.$recordIDs
                        \.$sourceDetails
                        \.$metadata
                        \.$split
                        \.$zipped
                        \.$allowsIncomplete
                        \.$opensApp
                    }
                } otherwise: {
                    Summary("Export \(\.$rawSamples) and \(\.$aggregates), \(\.$range), as \(\.$format)") {
                        \.$interval
                        \.$devices
                        \.$workoutRoutes
                        \.$workoutDetails
                        \.$workoutFiles
                        \.$zipped
                        \.$allowsIncomplete
                        \.$opensApp
                    }
                }
            } otherwise: {
                When(\.$format, .equalTo, .csv) {
                    Summary("Export \(\.$rawSamples) and \(\.$aggregates), \(\.$range), as \(\.$format)") {
                        \.$workoutRoutes
                        \.$workoutDetails
                        \.$workoutFiles
                        \.$layout
                        \.$dateFormat
                        \.$readableTypeNames
                        \.$recordIDs
                        \.$sourceDetails
                        \.$metadata
                        \.$split
                        \.$zipped
                        \.$allowsIncomplete
                        \.$opensApp
                    }
                } otherwise: {
                    Summary("Export \(\.$rawSamples) and \(\.$aggregates), \(\.$range), as \(\.$format)") {
                        \.$workoutRoutes
                        \.$workoutDetails
                        \.$workoutFiles
                        \.$zipped
                        \.$allowsIncomplete
                        \.$opensApp
                    }
                }
            }
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        let dates = try range.dates(from: start, to: end)
        var request = ExportRequest(
            selection: selection, configuration: await app.appliedConfig,
            startDate: dates.start, endDate: dates.end, format: format.format, zipped: zipped)
        request.csvOptions = csvOptions
        request.categoryLabels = TypeKnowledge.exportCategoryLabels
        return .result(value: try await files(for: request, allowsIncomplete: allowsIncomplete, opensApp: opensApp, in: app))
    }

    var selection: ExportSelection {
        let types = Set((rawSamples ?? []).flatMap(\.types).map(\.identifier))
        var list = AggregateList([])
        for config in (aggregates ?? []).flatMap({ $0.configs(every: interval.unit, from: devices.filter) }) { list.add(config) }
        return ExportSelection(
            types: types, aggregates: list.configs, includeWorkoutRoutes: workoutRoutes,
            includeWorkoutEnhancedData: workoutDetails, includeWorkoutFiles: workoutFiles)
    }

    var csvOptions: ExportCSVOptions {
        var options = ExportCSVOptions()
        options.layout = layout.layout
        options.dateFormat = dateFormat.format
        options.readableTypeNames = readableTypeNames
        options.includeRecordIDs = recordIDs
        options.includeSourceDetails = sourceDetails
        options.includeMetadata = metadata
        options.rowsPerFile = split.rows
        return options
    }
}

/// An export saved on the Export tab, as it is there now.
struct RunSavedExportIntent: ShortcutExportIntent {
    static let title: LocalizedStringResource = "Run Saved Export"
    static let description = IntentDescription(
        "Creates the files of an export you saved in PulsHealth.", categoryName: "Export", resultValueName: "Health Export")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @Parameter(title: "Saved Export") var savedExport: SavedExportEntity
    @Parameter(title: "Allow Incomplete Files", default: false) var allowsIncomplete: Bool
    @Parameter(title: "Open PulsHealth", default: false) var opensApp: Bool

    @Dependency private var app: AppModel

    static var parameterSummary: some ParameterSummary {
        Summary("Run \(\.$savedExport)") {
            \.$allowsIncomplete
            \.$opensApp
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        guard let saved = SavedExport.load().first(where: { $0.id == savedExport.id }) else {
            throw ShortcutProblem(String(localized: "“\(savedExport.name)” is no longer saved in PulsHealth.", comment: "%@ is the name of a saved export"))
        }
        let request = saved.draft.request(configuration: await app.appliedConfig, deviceID: nil)
        return .result(value: try await files(for: request, allowsIncomplete: allowsIncomplete, opensApp: opensApp, in: app))
    }
}

struct GetWorkoutIntent: ShortcutExportIntent {
    static let title: LocalizedStringResource = "Get Workout"
    static let description = IntentDescription(
        "Gets your latest workout, or all workouts of a date range, as files for other training apps or with all their data.",
        categoryName: "Export", searchKeywords: ["GPX", "TCX", "Strava", "Garmin"], resultValueName: "Workout Files")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @Parameter(title: "Workouts", default: .latest) var workouts: ShortcutWorkouts
    // Left empty it stands for all of them, which is what its name says then.
    @Parameter(title: "Any Activity") var activity: WorkoutActivityEntity?
    @Parameter(title: "Date Range", default: .last7Days) var range: ShortcutRange
    @Parameter(title: "Start Date") var start: Date?
    @Parameter(title: "End Date") var end: Date?
    @Parameter(title: "File Format", default: .activityFile) var format: ShortcutWorkoutFormat
    @Parameter(title: "Open PulsHealth", default: false) var opensApp: Bool

    @Dependency private var app: AppModel

    static var parameterSummary: some ParameterSummary {
        When(\.$workouts, .equalTo, .latest) {
            Summary("Get \(\.$workouts), \(\.$activity), as \(\.$format)") {
                \.$opensApp
            }
        } otherwise: {
            When(\.$range, .equalTo, .custom) {
                Summary("Get \(\.$workouts), \(\.$activity), \(\.$range) from \(\.$start) to \(\.$end), as \(\.$format)") {
                    \.$opensApp
                }
            } otherwise: {
                Summary("Get \(\.$workouts), \(\.$activity), \(\.$range), as \(\.$format)") {
                    \.$opensApp
                }
            }
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> {
        let latestOnly = workouts == .latest
        let dates = latestOnly ? (start: nil, end: nil) : try range.dates(from: start, to: end)
        let share: WorkoutShare = format == .activityFile ? .activityFile : .allData
        let activity = activity?.id
        let access = ExportSelection(
            types: [HealthTypeCatalog.workoutIdentifier], includeWorkoutRoutes: true, includeWorkoutEnhancedData: true)
        let began = ContinuousClock.now
        try await prepare(access, opensApp: opensApp, in: app)
        let app = app
        let files = try await withMoreTime(since: began) { _ in
            try await app.workoutsForShortcut(
                from: dates.start, to: dates.end, activity: activity, latestOnly: latestOnly, as: share)
        }
        return .result(value: files)
    }
}

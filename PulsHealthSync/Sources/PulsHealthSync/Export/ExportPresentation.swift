import Foundation

// What the app's export screen says, decided away from SwiftUI so it can be
// tested: which instant a "Last 30 days" starts at, what a selection amounts
// to, and — the part that matters — what each way an export can fail is
// called. Like `PairingConfirmation`, the wording is the contract: "no data"
// and "access was declined" are the same answer from HealthKit, and a screen
// that says only one of them sends half its readers the wrong way.

/// The time ranges the export screen offers. `startDate` is what goes into
/// `ExportRequest.startDate`.
public enum ExportRange: String, Codable, Sendable, CaseIterable, Identifiable {
    case last7Days, last30Days, lastYear, allTime

    public var id: String { rawValue }

    /// Start with a bounded 30-day export; longer ranges remain available.
    public static let `default` = ExportRange.last30Days

    public var title: String {
        switch self {
        case .last7Days: String(localized: "Last 7 days", bundle: .module, comment: "How far back an export reaches")
        case .last30Days: String(localized: "Last 30 days", bundle: .module, comment: "How far back an export reaches")
        case .lastYear: String(localized: "Last year", bundle: .module, comment: "How far back an export reaches")
        case .allTime: String(localized: "All time", bundle: .module, comment: "How far back an export reaches")
        }
    }

    /// Earliest sample start to export, or nil for all time.
    ///
    /// The start of the local day N days back, not `now − N × 86,400 s`: day
    /// buckets and activity rings are whole local days, and a range that begins
    /// mid-afternoon would open every daily series with a partial first day
    /// that looks like a bad day rather than a cut.
    public func startDate(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        let today = calendar.startOfDay(for: now)
        switch self {
        case .last7Days: return Self.startDate(days: 7, now: now, calendar: calendar)
        case .last30Days: return Self.startDate(days: 30, now: now, calendar: calendar)
        case .lastYear: return calendar.date(byAdding: .year, value: -1, to: today)
        case .allTime: return nil
        }
    }

    /// The same for a number of days of the person's own.
    public static func startDate(days: Int, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now))
    }

    /// Shown under the picker. Only all time needs one.
    ///
    /// "Hundreds of megabytes" is arithmetic over measured rows: 340,000 samples came
    /// to 41 MB as CSV and 212 MB as JSONL (about 120 and 620 bytes a row — the
    /// wire format carries each sample's time-zone context and source), and a
    /// Watch records a few thousand heart-rate samples a day.
    public var sizeNote: String? {
        switch self {
        case .allTime:
            String(localized: "Can be hundreds of megabytes and take several minutes.", bundle: .module, comment: "An export of all health data")
        default:
            nil
        }
    }
}

public extension ExportFormat {
    var title: String {
        switch self {
        case .csv: "CSV"
        case .jsonl: "JSONL"
        case .json: "JSON"
        }
    }
}

public extension ExportDataset {
    /// Row label on the result screen.
    var displayName: String {
        switch self {
        case .samples: String(localized: "Samples", bundle: .module, comment: "What an export holds, beside a number of rows")
        case .workouts: String(localized: "Workouts", bundle: .module, comment: "What an export holds, beside a number of rows")
        case .activity: String(localized: "Activity ring days", bundle: .module, comment: "What an export holds, beside a number of rows: days with activity rings")
        case .stateOfMind: String(localized: "State of Mind entries", bundle: .module, comment: "What an export holds, beside a number of rows. State of Mind is a feature of Apple’s Health app.")
        case .aggregates: String(localized: "Aggregate buckets", bundle: .module, comment: "What an export holds, beside a number of rows: the intervals totals and averages were computed for")
        case .workoutRoutes: String(localized: "Workout route points", bundle: .module, comment: "What an export holds, beside a number of rows: points of GPS routes")
        case .workoutSeries: String(localized: "Workout stream points", bundle: .module, comment: "What an export holds, beside a number of rows: values such as heart rate during workouts")
        case .ecg: String(localized: "ECG recordings", bundle: .module, comment: "What an export holds, beside a number of rows. ECG: electrocardiogram")
        case .heartbeatSeries: String(localized: "Heartbeat series", bundle: .module, comment: "What an export holds, beside a number of rows: recordings of single heartbeats")
        case .deletions: String(localized: "Deletion records", bundle: .module, comment: "What an export holds, beside a number of rows")
        }
    }
}

public extension ExportProgress.Phase {
    /// What the running screen says it is doing.
    var label: String {
        switch self {
        case .preparing: String(localized: "Preparing…", bundle: .module, comment: "What a running export is doing")
        case .activity: String(localized: "Reading activity rings…", bundle: .module, comment: "What a running export is doing")
        case .samples: String(localized: "Reading samples…", bundle: .module, comment: "What a running export is doing")
        case .aggregates: String(localized: "Computing aggregates…", bundle: .module, comment: "What a running export is doing")
        case .workoutRoutes: String(localized: "Reading workout routes…", bundle: .module, comment: "What a running export is doing")
        case .workoutStreams: String(localized: "Reading workout streams…", bundle: .module, comment: "What a running export is doing. Workout streams are values such as heart rate during a workout.")
        case .workoutFiles: String(localized: "Writing workout files…", bundle: .module, comment: "What a running export is doing: one file for each workout")
        case .finishing: String(localized: "Finishing…", bundle: .module, comment: "What a running export is doing")
        case .archiving: String(localized: "Zipping…", bundle: .module, comment: "What a running export is doing")
        }
    }
}

/// What an export of a selection would cover, for the screen's "what's
/// included" rows. Counts what `ExportPlan` will actually run: every aggregate
/// in the selection is exported, and the route and stream switches only mean
/// something when Workouts is selected.
public struct ExportSelectionSummary: Sendable, Equatable {
    public let typeCount: Int
    public let aggregateCount: Int
    public let includesWorkoutRoutes: Bool
    public let includesWorkoutStreams: Bool

    public init(selection: ExportSelection) {
        typeCount = selection.types.count
        aggregateCount = selection.aggregates.count
        let workouts = selection.types.contains(HealthTypeCatalog.workoutIdentifier)
        includesWorkoutRoutes = workouts && selection.includeWorkoutRoutes
        includesWorkoutStreams = workouts && selection.includeWorkoutEnhancedData
    }

    /// The applied selection: disabled aggregate configs are not counted.
    public init(configuration: SyncConfiguration) {
        self.init(selection: ExportSelection(configuration: configuration))
    }

    /// Mirrors `ExportPlan.hasAnythingToExport`, which is what makes
    /// `HealthExporter.run` throw `.nothingSelected`.
    public var isEmpty: Bool { typeCount == 0 && aggregateCount == 0 }
}

/// An export that produced no files, in words.
///
/// `suggestion` says which way out the screen should offer, because the two
/// commonest failures are fixed in different places and neither is inside the
/// export screen.
public struct ExportFailureCopy: Sendable, Equatable {
    public enum Suggestion: Sendable, Equatable {
        case none
        /// iOS Settings → Privacy & Security → Health.
        case healthAccess
        /// The Export tab's Data Types picker.
        case dataTypes
    }

    public let title: String
    public let message: String
    public let suggestion: Suggestion
    /// Per-type reasons, when the error carried any (`.failed`).
    public let issues: [ExportIssue]

    public init(title: String, message: String, suggestion: Suggestion = .none, issues: [ExportIssue] = []) {
        self.title = title
        self.message = message
        self.suggestion = suggestion
        self.issues = issues
    }

    /// Nil for cancellation: the user asked for that, and it is not a failure.
    public init?(error: Error) {
        if error is CancellationError { return nil }
        guard let exportError = error as? HealthExportError else {
            self.init(
                title: String(localized: "The Export Didn't Finish", bundle: .module, comment: "Title of a message about an export"),
                message: ErrorScrubber.describe(error, limit: ErrorScrubber.displayLimit)
                    + "\n\n" + String(localized: "Nothing was kept. You can try again.", bundle: .module, comment: "After the reason why an export failed"))
            return
        }
        switch exportError {
        case .healthDataUnavailable:
            self.init(
                title: String(localized: "Health Isn't Available Here", bundle: .module, comment: "Title of a message about an export"),
                message: String(
                    localized: "This device has no Apple Health data to read, so there is nothing to export.",
                    bundle: .module))
        case .deviceLocked:
            self.init(
                title: String(localized: "iPhone Is Locked", bundle: .module, comment: "Title of a message about an export"),
                message: String(
                    localized: "Health data can't be read while the iPhone is locked. Unlock it, keep PulsHealth open, and try again.",
                    bundle: .module))
        case .nothingSelected:
            self.init(
                title: String(localized: "Nothing Selected", bundle: .module, comment: "Title of a message about an export"),
                message: String(
                    localized: "No data types are selected. Choose some under Data on the Export tab.",
                    bundle: .module, comment: "Data and Export are names in the app."),
                suggestion: .dataTypes)
        case .noData:
            // HealthKit answers a declined read exactly like an empty one, so
            // both readings are given, the innocent one first.
            self.init(
                title: String(localized: "Nothing to Export", bundle: .module, comment: "Title of a message about an export"),
                message: String(
                    localized: "Apple Health has no data for these types in this time. Try a longer time, or check Settings → Privacy & Security → Health → PulsHealth.",
                    bundle: .module, comment: "The path leads through the iPhone’s Settings app."),
                suggestion: .healthAccess)
        case .failed(let issues):
            self.init(
                title: String(localized: "Nothing Could Be Read", bundle: .module, comment: "Title of a message about an export"),
                message: String(
                    localized: "Every selected type failed, so no file was written. If the iPhone locked during the export, unlock it and try again; otherwise check Health access under Settings → Privacy & Security → Health → PulsHealth.",
                    bundle: .module, comment: "The path leads through the iPhone’s Settings app."),
                suggestion: .healthAccess,
                issues: issues)
        case .invalidOptions(let reason):
            self.init(title: String(localized: "Check Export Options", bundle: .module, comment: "Title of a message about an export"), message: reason)
        case .writeFailed(let reason):
            self.init(
                title: String(localized: "The Files Couldn't Be Written", bundle: .module, comment: "Title of a message about an export"),
                message: reason + "\n\n" + String(
                    localized: "The usual cause is a full iPhone. The partial files were removed; free some space, or choose a shorter time range.",
                    bundle: .module, comment: "After the reason why the files of an export could not be written"))
        }
    }
}

public extension ExportResult {
    /// Rows that are actually in `files`, per dataset. `rowCounts` counts what
    /// HealthKit returned — for a CSV export that includes the ECG and heartbeat
    /// rows the format has no file for, which `notRepresented`
    /// lists separately. A screen that says "what's in it" wants this one, or
    /// it lists three heartbeat series as exported and then, a section later,
    /// as left out.
    var writtenRowCounts: [ExportDataset: Int] {
        rowCounts.filter { notRepresented[$0.key] == nil }
    }

    var writtenRows: Int { csvFileRows ?? writtenRowCounts.values.reduce(0, +) }
}

public extension ExportIssue {
    /// The name of `type` on screen, or nil when the issue concerns no one
    /// type. An identifier the catalog does not know is shown as it is.
    var typeDisplayName: String? {
        type.map(HealthTypeCatalog.localizedName(for:))
    }
}

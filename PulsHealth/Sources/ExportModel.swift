import Foundation
import Observation
import PulsHealthSync
import UIKit

/// State of the Export tab (`ExportView`): the draft being built, the run in
/// flight, and the finished export waiting to be shared.
///
/// Owned by `AppModel` rather than by the view, for two reasons. A run takes
/// minutes on a phone with years of data, and leaving the screen must not end
/// it or lose its result. And the files it stages are health data at rest on
/// the device, which the privacy policy says is short-lived — so their lifetime
/// is managed in one place, here, instead of wherever a view happened to be
/// when it disappeared:
///
/// - `AppModel.init` clears the staging root at every launch, before an export
///   can exist, which also sweeps up whatever a crash or force-quit left;
/// - starting an export deletes the previous one first;
/// - the share sheet reporting `completed` deletes the files it just handed
///   over (`shareFinished`), and New Export does it on request.
///
/// None of those can run during an export (`removeAllExports()` must not): the
/// launch one precedes any run, and the rest are refused while `isRunning`.
///
/// The export itself never goes near the app's engine — `HealthExporter` builds
/// a throwaway one per run (CLAUDE.md, "Export never shares sync state"). The
/// real engine is used here for exactly two things: its `deviceID`, so a
/// replayed JSONL is attributed to this install, and — through the `authorize`
/// closure — the HealthKit permission request, which is per-app.
@MainActor
@Observable
final class ExportModel {
    /// A finished export. `result.files` exist on disk for as long as it does.
    struct Finished {
        let result: ExportResult
        /// The draft the run was started from, as it was then.
        let draft: ExportDraft
        /// The range actually used, for the screen: a preset's title, or the custom dates.
        let rangeLabel: String
        /// The app left the foreground at some point during the run. iOS locks
        /// HealthKit with the device, so this is the usual reason behind a list
        /// of failed types, and the screen says so instead of leaving a column
        /// of "database inaccessible" to be decoded.
        let wasBackgrounded: Bool
        /// From a saved export: the draft on the tab was not used and stays.
        var isSaved = false
    }

    enum State {
        case idle
        case running(ExportProgress)
        case finished(Finished)
    }

    /// Why the screen is back at its controls without a result, if it is.
    enum Notice: Equatable {
        case cancelled
        case failed(ExportFailureCopy)
    }

    /// What the next export covers. Lives for the session: leaving the tab
    /// keeps it, a launch starts over.
    var draft: ExportDraft {
        didSet {
            if draft.csvOptions != oldValue.csvOptions || draft.zipped != oldValue.zipped { saveOptions() }
        }
    }
    private(set) var state: State = .idle
    /// What the export in flight was started from: `draft`, or a saved one's.
    private(set) var runningDraft: ExportDraft?
    var showsDraft = true
    /// The drawer with the saved exports.
    var showsSaved = false
    /// Waits for the drawer to close.
    @ObservationIgnored private var savedToRun: SavedExport?
    /// Newest first.
    private(set) var saved: [SavedExport]
    /// The saved export whose data is being changed on the tab; Save keeps its place.
    private(set) var editing: SavedExport.ID?
    private(set) var notice: Notice?

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var draft = ExportDraft()
        if let saved = Self.savedOptions(in: defaults) {
            draft.csvOptions = saved.csv
            draft.zipped = saved.zipped
        }
        self.draft = draft
        saved = SavedExport.load(from: defaults)
    }

    // MARK: - Saved exports

    /// Keeps `draft` under a name: over the one being edited or
    /// of that name, or as a new one.
    func save(_ draft: ExportDraft, as name: String) {
        if let index = saved.firstIndex(where: { $0.id == editing }) ?? saved.firstIndex(where: { $0.name == name }) {
            saved[index].name = name
            saved[index].draft = draft
        } else {
            saved.insert(SavedExport(name: name, draft: draft), at: 0)
        }
        editing = nil
        SavedExport.store(saved, in: defaults)
    }

    /// A new name or range from its own page.
    func update(_ export: SavedExport) {
        guard let index = saved.firstIndex(where: { $0.id == export.id }), saved[index] != export else { return }
        saved[index] = export
        SavedExport.store(saved, in: defaults)
    }

    func deleteSaved(_ id: SavedExport.ID) {
        saved.removeAll { $0.id == id }
        if editing == id { editing = nil }
        SavedExport.store(saved, in: defaults)
    }

    /// Closes the drawer, then runs. Not before: iOS would put the Health sheet
    /// on the closing drawer, where it never shows and never answers.
    func closeSaved(thenRun export: SavedExport) {
        savedToRun = export
        showsSaved = false
    }

    /// Once, when the drawer has closed.
    func takeSavedToRun() -> SavedExport? {
        defer { savedToRun = nil }
        return savedToRun
    }

    /// Puts a saved export on the tab, where its data and format are changed.
    func edit(_ export: SavedExport) {
        guard !isRunning else { return }
        prepareDraft()
        draft = export.draft
        editing = export.id
        showsSaved = false
    }

    // MARK: - More options

    /// How files are written, kept between launches so that readable dates are
    /// chosen once. Never the selection: types and aggregates start empty.
    private struct SavedOptions: Codable {
        var csv: ExportCSVOptions
        var zipped: Bool
    }

    private static let optionsKey = "export.fileOptions"

    /// Nil when nothing was saved, or by a version with other options.
    private static func savedOptions(in defaults: UserDefaults) -> SavedOptions? {
        guard let data = defaults.data(forKey: optionsKey),
              var saved = try? JSONDecoder().decode(SavedOptions.self, from: data) else { return nil }
        // Needs daily aggregates, and a launch starts without any selected.
        if saved.csv.layout == .dailySummary { saved.csv.layout = .datasets }
        return saved
    }

    private func saveOptions() {
        let options = SavedOptions(csv: draft.csvOptions, zipped: draft.zipped)
        defaults.set(try? JSONEncoder().encode(options), forKey: Self.optionsKey)
    }

    // MARK: - The draft

    /// Add a type to the draft ("Export This Type" on a type's page).
    func include(type id: String) {
        guard !isRunning else { return }
        prepareDraft()
        draft.types.insert(id)
    }

    /// A new selection returns to the builder; an active run is never touched.
    func prepareDraft() {
        guard !isRunning else { return }
        showsDraft = true
        notice = nil
    }

    func clearSelection() {
        guard !isRunning else { return }
        prepareDraft()
        editing = nil
        draft.types = []
        draft.aggregates = []
        draft.includeWorkoutRoutes = false
        draft.includeWorkoutEnhancedData = false
        draft.includeWorkoutFiles = false
    }

    var isRunning: Bool {
        if case .running = state { return true }
        return false
    }

    /// Start an export of the draft, or of a saved one. `configuration` is the applied one, and
    /// supplies only what `ExportRequest` takes from it: batch size,
    /// concurrency, the user ID and the aggregate grid anchor. What is
    /// exported is the draft's.
    ///
    /// - Parameters:
    ///   - saved: what to export instead of `draft`, which stays as it is.
    ///   - engine: the app's real engine — read for its device ID only.
    ///   - authorize: asks HealthKit for read access to the selection. Awaited,
    ///     because the exporter never prompts and an un-requested type comes
    ///     back as a failure; see `AppModel.requestHealthAccessForExport`.
    func start(
        saved: SavedExport? = nil, configuration: SyncConfiguration, engine: HealthSyncEngine,
        authorize: @escaping @MainActor () async -> Void
    ) {
        guard !isRunning else { return }
        // One staged export at a time: the previous one's files go before the
        // new run writes anything. Safe here and nowhere later — nothing is
        // running, and `removeAllExports()` would pull the directory out from
        // under a run that was.
        if ShortcutFiles.running == 0 {
            HealthExporter.removeAllExports()
        } else if case .finished(let finished) = state {
            // A shortcut's export works in the same place just now.
            HealthExporter.remove(finished.result)
        }
        notice = nil
        showsDraft = false
        state = .running(ExportProgress(phase: .preparing))
        let draft = saved?.draft ?? draft
        runningDraft = draft
        task = Task { [weak self] in
            await self?.run(
                configuration: configuration, draft: draft, isSaved: saved != nil,
                engine: engine, authorize: authorize)
        }
    }

    /// Cooperative: the sweep stops at its next page, `HealthExporter` deletes
    /// what it wrote and throws `CancellationError`, and `run` lands on idle.
    func cancel() {
        task?.cancel()
    }

    /// New Export, and Try Again after an incomplete one: delete the files and
    /// return to the controls.
    func discard() {
        guard case .finished(let finished) = state else { return }
        HealthExporter.remove(finished.result)
        state = .idle
        showsDraft = true
    }

    /// The share sheet closed. Only `completed` deletes: a sheet the user
    /// swiped away handed the files to nobody, and they may open it again.
    func shareFinished(completed: Bool) {
        guard completed, case .finished(let finished) = state else { return }
        HealthExporter.remove(finished.result)
        state = .idle
        if finished.isSaved { prepareDraft() } else { clearSelection() }
    }

    /// The run ended with files. A complete export is done with, so the next
    /// one starts from nothing; an incomplete one keeps its selection for
    /// another try.
    func finish(_ finished: Finished) {
        state = .finished(finished)
        guard finished.result.isComplete, !finished.isSaved else { return }
        editing = nil
        var next = ExportDraft()
        next.format = draft.format
        next.zipped = draft.zipped
        next.csvOptions = draft.csvOptions
        // Needs daily aggregates, and none are selected now.
        if next.csvOptions.layout == .dailySummary { next.csvOptions.layout = .datasets }
        draft = next
    }

    // MARK: - The run

    private func run(
        configuration: SyncConfiguration, draft: ExportDraft, isSaved: Bool,
        engine: HealthSyncEngine, authorize: @MainActor () async -> Void
    ) async {
        let selection = draft.selection()
        let started = Date()
        let rangeLabel = draft.rangeLabel()
        // Both for the activity log, so in English.
        let logRange = draft.logRangeLabel()
        let coverage = "\(selection.types.count) type\(selection.types.count == 1 ? "" : "s")"
            + (selection.aggregates.isEmpty
                ? "" : ", \(selection.aggregates.count) aggregate\(selection.aggregates.count == 1 ? "" : "s")")
        // A device that locks mid-run turns every remaining type into a
        // failure, so for the length of the run: no auto-lock, and a
        // background-task assertion so a glance at another app does not
        // suspend the process mid-file. Neither survives the user locking the
        // phone on purpose — `wasBackgrounded` is for that. Both end on every
        // way out of this function.
        let application = UIApplication.shared
        application.isIdleTimerDisabled = true
        // A class, not a captured `var`: the expiration handler is an escaping
        // closure, and it and the `defer` both need to end the same assertion
        // exactly once.
        let assertion = BackgroundAssertion()
        assertion.begin(named: "Health data export")
        let backgrounded = BackgroundWatch()
        defer {
            application.isIdleTimerDisabled = false
            assertion.end()
            backgrounded.stop()
        }

        await authorize()
        // The activity log is the app's account of what it did; an export belongs
        // in it. Counts and outcomes only, like every other line there.
        await engine.eventLog.log(
            .info, "Export to \(draft.zipped ? "zipped " : "")\(draft.format.title) (\(logRange), \(coverage)) started")

        // Progress arrives on the exporter's executor, once per written batch
        // — hundreds of times over a large export, in bursts. Newest-only
        // buffering delivers them to the main actor in order and drops the
        // ones the screen would never have drawn, without a Task per batch.
        let (updates, continuation) = AsyncStream.makeStream(
            of: ExportProgress.self, bufferingPolicy: .bufferingNewest(1))
        let display = Task { [weak self] in
            for await progress in updates {
                guard let self, self.isRunning else { continue }
                self.state = .running(progress)
                // Batch completions arrive in bursts from concurrent types.
                // Keep the display readable while buffering the newest update.
                try? await Task.sleep(for: .milliseconds(200))
            }
        }

        let outcome: Result<ExportResult, Error>
        do {
            try Task.checkCancellation()
            let request = draft.request(
                configuration: configuration, deviceID: await engine.store.deviceID, now: started)
            outcome = .success(try await HealthExporter().run(request) { continuation.yield($0) })
        } catch {
            outcome = .failure(error)
        }
        // Drain the display task before writing the final state, or a progress
        // update still in flight could put `.running` back over it.
        continuation.finish()
        await display.value

        switch outcome {
        case .success(let result):
            finish(Finished(
                result: result, draft: draft, rangeLabel: rangeLabel,
                wasBackgrounded: backgrounded.didEnterBackground, isSaved: isSaved))
            let missing = result.failures.count + result.unmappableSamples.count
            await engine.eventLog.log(
                result.isComplete ? .info : .warn,
                "Export finished (\(logRange), \(coverage)): \(result.writtenRows.logString) rows, "
                    + "\(Int(result.totalBytes).logByteString), \(result.duration.logDuration)"
                    + (result.isComplete ? "" : " — incomplete, \(missing) type\(missing == 1 ? "" : "s") not fully read"))
        case .failure(let error):
            // A throw always means no files (`HealthExporter.run`).
            state = .idle
            if let copy = ExportFailureCopy(error: error) {
                notice = .failed(copy)
                await engine.eventLog.log(.error, "Export failed: \(Self.logTitle(of: error))")
            } else {
                notice = .cancelled
                await engine.eventLog.log(.info, "Export cancelled — nothing kept")
            }
        }
        task = nil
        runningDraft = nil
    }

    /// `ExportFailureCopy`'s title in English, for the activity log.
    private static func logTitle(of error: Error) -> String {
        switch error as? HealthExportError {
        case .healthDataUnavailable: "Health Isn't Available Here"
        case .deviceLocked: "iPhone Is Locked"
        case .nothingSelected: "Nothing Selected"
        case .noData: "Nothing to Export"
        case .failed: "Nothing Could Be Read"
        case .invalidOptions: "Check Export Options"
        case .writeFailed: "The Files Couldn't Be Written"
        case nil: "The Export Didn't Finish"
        }
    }
}

/// One `beginBackgroundTask` assertion, ended exactly once whether the run
/// finishes first or iOS calls time on it.
@MainActor
private final class BackgroundAssertion {
    private var identifier = UIBackgroundTaskIdentifier.invalid

    func begin(named name: String) {
        identifier = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            // Out of background time. Ending the assertion is mandatory — iOS
            // kills an app that does not — and it is all this does: the run is
            // left alone, to be suspended with the process and to carry on if
            // the user comes back. What it could not read meanwhile it reports.
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard identifier != .invalid else { return }
        UIApplication.shared.endBackgroundTask(identifier)
        identifier = .invalid
    }
}

/// Remembers whether the app entered the background while it was watching.
@MainActor
private final class BackgroundWatch {
    private(set) var didEnterBackground = false
    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.didEnterBackground = true }
        }
    }

    func stop() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }
}

/// What the Export tab is about to export, built on the tab and handed to
/// `ExportRequest` as a whole when Create Export is tapped. Its selection
/// starts empty each launch and nothing changed here reaches the sync configuration.
struct ExportDraft: Equatable {
    /// HealthKit type identifiers explicitly selected for this export.
    var types: Set<String> = []
    /// Aggregates, edited through the same picker and type pages as Sync's
    /// (`AggregateScope.export`), independent of the sync config's.
    var aggregates: [AggregateConfig] = []
    var includeWorkoutRoutes = false
    var includeWorkoutEnhancedData = false
    /// A file for each workout that training apps open.
    var includeWorkoutFiles = false
    /// The preset in force while `customRange` is false.
    var range: ExportRange = .default
    /// True: the range is the last `customDays` days, or
    /// `customStart..<customEnd`, instead of `range`.
    var customRange = false
    /// Which of the two a custom range is.
    var countsDays = true
    var customDays = 14
    /// Earliest sample start, taken as the start of its local day.
    var customStart: Date
    /// Exclusive end. The screen shows and edits the last *inclusive* day
    /// (`lastCustomDay`), which is the local day before this instant.
    var customEnd: Date
    var csvOptions = ExportCSVOptions()
    var format: ExportFormat = .csv
    /// Hand over one `.zip` instead of the loose files (`ExportRequest.zipped`).
    var zipped = false

    init(now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        customStart = calendar.date(byAdding: .day, value: -30, to: today) ?? today
        customEnd = now
    }

    var selectedTypeCount: Int { types.union(aggregates.map(\.typeIdentifier)).count }

    func selection() -> ExportSelection {
        ExportSelection(
            types: types,
            aggregates: aggregates,
            includeWorkoutRoutes: includeWorkoutRoutes,
            includeWorkoutEnhancedData: includeWorkoutEnhancedData,
            includeWorkoutFiles: includeWorkoutFiles)
    }

    /// The whole export, from what is on the screen. The dates are worked out
    /// here, so "last 30 days" ends now, whenever the draft was made.
    /// `configuration` supplies what `ExportRequest` takes from it.
    func request(configuration: SyncConfiguration, deviceID: String?, now: Date = Date()) -> ExportRequest {
        let dates = dates(now: now)
        var request = ExportRequest(
            selection: selection(), configuration: configuration,
            startDate: dates.start, endDate: dates.end,
            format: format, zipped: zipped, deviceID: deviceID)
        request.csvOptions = csvOptions
        request.categoryLabels = TypeKnowledge.exportCategoryLabels
        return request
    }

    /// What goes into `ExportRequest.startDate` / `.endDate`. A preset has no
    /// end (nil = now). A custom range starts at the start of its first day
    /// and ends at its exclusive end, unless that end falls in today or later:
    /// a range that reaches today means "to now" (nil), whatever instant of
    /// today the draft happens to hold.
    func dates(now: Date = Date(), calendar: Calendar = .current) -> (start: Date?, end: Date?) {
        guard customRange else { return (range.startDate(now: now, calendar: calendar), nil) }
        if countsDays { return (ExportRange.startDate(days: customDays, now: now, calendar: calendar), nil) }
        let start = calendar.startOfDay(for: customStart)
        let end = customEnd > calendar.startOfDay(for: now) ? nil : customEnd
        return (start, end)
    }

    /// The last day a custom range includes, as the start of that local day.
    func lastCustomDay(calendar: Calendar = .current) -> Date {
        let before = customEnd.addingTimeInterval(-1)
        return calendar.startOfDay(for: max(before, customStart))
    }

    /// Set the custom range's end from its last inclusive day: the exclusive
    /// end is the start of the day after.
    mutating func setLastCustomDay(_ day: Date, calendar: Calendar = .current) {
        let dayStart = calendar.startOfDay(for: day)
        customEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        if customStart > dayStart { customStart = dayStart }
    }

    /// The range in words, for the running and finished screens: a preset's
    /// title, or "Mar 1 – Jun 30, 2026".
    func rangeLabel(calendar: Calendar = .current) -> String {
        guard customRange else { return range.title }
        if countsDays {
            return String(localized: "Last \(customDays) days", comment: "The days whose data is shared, up to today").withLocalDigits
        }
        return customLabel(calendar: calendar, locale: AppLanguage.locale)
    }

    /// The same in English, for the activity log.
    func logRangeLabel(calendar: Calendar = .current) -> String {
        guard !customRange else {
            if countsDays { return customDays == 1 ? "Last day" : "Last \(customDays) days" }
            return customLabel(calendar: calendar, locale: Locale(identifier: "en_US"))
        }
        return switch range {
        case .last7Days: "Last 7 days"
        case .last30Days: "Last 30 days"
        case .lastYear: "Last year"
        case .allTime: "All time"
        }
    }

    private func customLabel(calendar: Calendar, locale: Locale) -> String {
        let start = calendar.startOfDay(for: customStart)
        let last = lastCustomDay(calendar: calendar)
        if start == last { return start.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale)) }
        return (start..<last).formatted(Date.IntervalFormatStyle(date: .abbreviated, time: .omitted, locale: locale))
    }
}

// Kept in a saved export (`SavedExport`).
extension ExportDraft: Codable {
    private enum CodingKeys: String, CodingKey {
        case types, aggregates, includeWorkoutRoutes, includeWorkoutEnhancedData, includeWorkoutFiles
        case range, customRange, countsDays, customDays, customStart, customEnd, csvOptions, format, zipped
    }

    /// What an earlier version did not save has its default. The selection and
    /// the range have none: an export of something else is worse than none.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        types = try values.decode(Set<String>.self, forKey: .types)
        aggregates = try values.decode([AggregateConfig].self, forKey: .aggregates)
        includeWorkoutRoutes = try values.decodeIfPresent(Bool.self, forKey: .includeWorkoutRoutes) ?? false
        includeWorkoutEnhancedData = try values.decodeIfPresent(Bool.self, forKey: .includeWorkoutEnhancedData) ?? false
        includeWorkoutFiles = try values.decodeIfPresent(Bool.self, forKey: .includeWorkoutFiles) ?? false
        customRange = try values.decode(Bool.self, forKey: .customRange)
        // Before there was a number of days, a custom range was two dates.
        countsDays = try values.decodeIfPresent(Bool.self, forKey: .countsDays) ?? !customRange
        customDays = try values.decodeIfPresent(Int.self, forKey: .customDays) ?? customDays
        if try values.decode(String.self, forKey: .range) == "last90Days" {
            // A range the tab had until 2.8.
            if !customRange { (customRange, customDays) = (true, 90) }
        } else {
            range = try values.decode(ExportRange.self, forKey: .range)
        }
        customStart = try values.decode(Date.self, forKey: .customStart)
        customEnd = try values.decode(Date.self, forKey: .customEnd)
        csvOptions = (try? values.decode(ExportCSVOptions.self, forKey: .csvOptions)) ?? ExportCSVOptions()
        format = try values.decode(ExportFormat.self, forKey: .format)
        zipped = try values.decodeIfPresent(Bool.self, forKey: .zipped) ?? false
    }
}

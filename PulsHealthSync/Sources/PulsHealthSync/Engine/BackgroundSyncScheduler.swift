#if canImport(BackgroundTasks) && !os(macOS)
import BackgroundTasks
import Foundation
import os

/// Synchronous claim gate shared by a background task's work and expiration
/// paths. Expiration handlers cannot `await`, so a small lock is the simplest
/// way to select exactly one owner. The expiration owner must complete the
/// system task synchronously; the normal owner claims only in its final
/// non-suspending completion tail. Cleanup/telemetry continues best-effort.
final class BackgroundTaskCompletionGate: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false

    /// Claim completion ownership and perform the winner's entire synchronous
    /// completion tail before releasing the lock. A competing path can never
    /// observe `claimed` while the winner is still pre-completion.
    func claim(performing completion: () -> Void) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !claimed else { return false }
        claimed = true
        completion()
        return true
    }

    /// Serialize non-completion mutations (continued-task progress) with the
    /// final claim. If this body runs, a later claim cannot complete the system
    /// task until the mutation has finished; after a claim, it never runs.
    func performIfUnclaimed(_ body: () -> Void) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !claimed else { return false }
        body()
        return true
    }
}

/// Durable diagnostic state for the periodic catch-up request. A submitted task
/// is only a request to iOS, not evidence that execution was granted; keeping
/// these timestamps separate makes that distinction visible in the app.
public struct BackgroundTaskScheduleStatus: Codable, Sendable, Equatable {
    public var lastPendingCheckAt: Date?
    public var isPending = false
    public var pendingEarliestBeginDate: Date?
    public var lastSubmittedAt: Date?
    public var lastSubmissionError: String?
    public var lastLaunchedAt: Date?
    public var lastCompletedAt: Date?
    public var lastOutcome: String?

    public init() {}
}

/// Schedules two periodic tasks behind HealthKit's background delivery, for
/// wake-ups that are missed (Low Power Mode, delivery throttling). The
/// `BGAppRefreshTask` is short and comes when iOS expects the person to use the
/// app, so usually while Health is readable. The `BGProcessingTask` has more
/// time, but comes while the device is idle, which often means locked.
///
/// Requires in the app target:
///  - "Background Modes" capability with "Background processing" and
///    "Background fetch"
///  - Info.plist `BGTaskSchedulerPermittedIdentifiers` containing
///    `catchupTaskIdentifier`, `refreshTaskIdentifier` and the
///    `backfillPermittedIdentifier` wildcard
///  - `register()` called before app launch finishes.
///
/// Task identifiers derive from the app's bundle identifier
/// (`<bundle id>.healthsync.catchup`, `<bundle id>.healthsync.refresh`,
/// `<bundle id>.backfill.run`) so a fork that ships under its own bundle ID
/// needs no code change — its Info.plist lists the first two after
/// `$(PRODUCT_BUNDLE_IDENTIFIER)` and `$(PRODUCT_BUNDLE_IDENTIFIER).backfill.*`. Pass explicit identifiers to
/// override the derivation.
public final class BackgroundSyncScheduler: Sendable {
    /// Identifier of the periodic catch-up `BGProcessingTask`.
    public let catchupTaskIdentifier: String
    /// Identifier of the regular short `BGAppRefreshTask`.
    public let refreshTaskIdentifier: String
    /// Identifier the iOS 26 continued-processing backfill registers and submits.
    public let backfillTaskIdentifier: String

    /// Bundle identifier the derivations fall back to when the main bundle has
    /// none (unit tests, command-line hosts); matches the reference app's,
    /// which is the identifier on its App Store record.
    public static let fallbackBundleIdentifier = "com.pulsHealth.PulsHealth"

    /// Catch-up identifier for a bundle ID. Nil/empty (no main bundle) keeps
    /// the historical literal `com.puls.healthsync.catchup` — the string this
    /// class hardcoded before identifiers were derived from the bundle ID. It
    /// is frozen on purpose and deliberately does *not* follow the app's
    /// bundle-ID rename: it is a record of what older builds registered, not a
    /// derivative of the current prefix, and no shipping app reaches it
    /// (`Bundle.main.bundleIdentifier` is always set in an app bundle).
    public static func catchupTaskIdentifier(bundleIdentifier: String?) -> String {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else {
            return "com.puls.healthsync.catchup"
        }
        return "\(bundleIdentifier).healthsync.catchup"
    }

    public static func refreshTaskIdentifier(bundleIdentifier: String?) -> String {
        "\(bundleIdentifier.flatMap { $0.isEmpty ? nil : $0 } ?? fallbackBundleIdentifier).healthsync.refresh"
    }

    /// iOS 26 continued-processing identifiers must be `<bundle id>.<context>.*`;
    /// the wildcard goes in `BGTaskSchedulerPermittedIdentifiers`.
    public static func continuedBackfillPermittedIdentifier(bundleIdentifier: String) -> String {
        "\(bundleIdentifier).backfill.*"
    }

    public static func continuedBackfillRegistrationIdentifier(bundleIdentifier: String) -> String {
        "\(bundleIdentifier).backfill.run"
    }

    /// Identifiers derived from `Bundle.main`, the defaults `init` uses.
    public static var defaultCatchupTaskIdentifier: String {
        catchupTaskIdentifier(bundleIdentifier: Bundle.main.bundleIdentifier)
    }
    public static var defaultRefreshTaskIdentifier: String {
        refreshTaskIdentifier(bundleIdentifier: Bundle.main.bundleIdentifier)
    }
    public static var defaultBackfillTaskIdentifier: String {
        continuedBackfillRegistrationIdentifier(
            bundleIdentifier: Bundle.main.bundleIdentifier ?? fallbackBundleIdentifier)
    }
    public static var defaultBackfillPermittedIdentifier: String {
        continuedBackfillPermittedIdentifier(
            bundleIdentifier: Bundle.main.bundleIdentifier ?? fallbackBundleIdentifier)
    }

    private let engine: HealthSyncEngine
    private let alsoCatchUp: @Sendable (WakeTrigger) async -> Void
    /// What the submitted continued-processing task is to run. iOS runs one
    /// at a time.
    private struct ContinuedRun: Sendable {
        let id = UUID()
        let engine: HealthSyncEngine
        let work: @Sendable () async -> Void
        /// Called once: with true when the task ended, with false when iOS
        /// never started it.
        var ended: @Sendable (Bool) -> Void = { _ in }
        var hasStarted = false
    }
    private let continuedRun = OSAllocatedUnfairLock<ContinuedRun?>(initialState: nil)
    private let logger = Logger(subsystem: PulsLog.subsystem, category: "background")
    private let statusLock = NSLock()
    private static let statusDefaultsKey = "PulsHealthSync.backgroundTaskScheduleStatus"

    /// - Parameter alsoCatchUp: what else a wake does, even while the iPhone is
    ///   locked: after `engine`'s own sync in a catch-up, beside it in a
    ///   refresh. Told which of the two it is, and cancelled with the wake.
    public init(
        engine: HealthSyncEngine,
        catchupTaskIdentifier: String = BackgroundSyncScheduler.defaultCatchupTaskIdentifier,
        refreshTaskIdentifier: String = BackgroundSyncScheduler.defaultRefreshTaskIdentifier,
        backfillTaskIdentifier: String = BackgroundSyncScheduler.defaultBackfillTaskIdentifier,
        alsoCatchUp: @escaping @Sendable (WakeTrigger) async -> Void = { _ in }
    ) {
        self.engine = engine
        self.alsoCatchUp = alsoCatchUp
        self.catchupTaskIdentifier = catchupTaskIdentifier
        self.refreshTaskIdentifier = refreshTaskIdentifier
        self.backfillTaskIdentifier = backfillTaskIdentifier
    }

    /// Must run before `application(_:didFinishLaunchingWithOptions:)` returns.
    public func register() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: catchupTaskIdentifier, using: nil
        ) { [self] task in
            guard let task = task as? BGProcessingTask else { return }
            updateScheduleStatus {
                $0.lastLaunchedAt = Date()
                $0.isPending = false
                $0.pendingEarliestBeginDate = nil
            }
            scheduleNext()
            handle(task, trigger: .backgroundProcessing)
        }
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: refreshTaskIdentifier, using: nil
        ) { [self] task in
            guard let task = task as? BGAppRefreshTask else { return }
            scheduleRefresh()
            handle(task, trigger: .backgroundRefresh)
        }
    }

    /// Asks for the next short refresh. iOS decides when, from how the app is
    /// used; an hour is how often a steady stream of readings is worth it.
    private func scheduleRefresh(earliestIn interval: TimeInterval = 3600) {
        let request = BGAppRefreshTaskRequest(identifier: refreshTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        do { try BGTaskScheduler.shared.submit(request) } catch {
            // Common in Simulator / when Background App Refresh is off.
            logger.warning("Could not schedule refresh task: \(error)")
        }
    }

    /// Ensure that a refresh and a catch-up request are pending, without
    /// replacing one and pushing its earliest begin date into the future.
    public func ensureScheduled(earliestIn interval: TimeInterval = 4 * 3600) async {
        let (pendingDate, isRefreshPending): (Date?, Bool) = await withCheckedContinuation { continuation in
            BGTaskScheduler.shared.getPendingTaskRequests { requests in
                let date = requests.first(where: { $0.identifier == self.catchupTaskIdentifier })?.earliestBeginDate
                continuation.resume(returning: (date, requests.contains { $0.identifier == self.refreshTaskIdentifier }))
            }
        }
        if !isRefreshPending { scheduleRefresh() }
        updateScheduleStatus {
            $0.lastPendingCheckAt = Date()
            $0.isPending = pendingDate != nil
            $0.pendingEarliestBeginDate = pendingDate
            if pendingDate != nil { $0.lastSubmissionError = nil }
        }
        if pendingDate == nil {
            scheduleNext(earliestIn: interval)
        }
    }

    public func scheduleStatus() -> BackgroundTaskScheduleStatus {
        statusLock.withLock { loadScheduleStatus() }
    }

    public func scheduleNext(earliestIn interval: TimeInterval = 4 * 3600) {
        let request = BGProcessingTaskRequest(identifier: catchupTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        request.requiresNetworkConnectivity = true
        request.requiresExternalPower = false
        do {
            try BGTaskScheduler.shared.submit(request)
            self.updateScheduleStatus {
                $0.lastSubmittedAt = Date()
                $0.lastSubmissionError = nil
                $0.isPending = true
                $0.pendingEarliestBeginDate = request.earliestBeginDate
            }
            logger.info("Scheduled catch-up task, earliest in \(Int(interval))s")
        } catch {
            updateScheduleStatus {
                $0.lastSubmittedAt = Date()
                $0.lastSubmissionError = String(describing: error)
                $0.isPending = false
                $0.pendingEarliestBeginDate = nil
            }
            // Common in Simulator / when Background App Refresh is off.
            logger.warning("Could not schedule catch-up task: \(error)")
        }
    }

    /// BGTask isn't Sendable, but `setTaskCompleted` is safe from any thread.
    private struct TaskBox: @unchecked Sendable {
        let task: BGTask
    }

    /// The diagnostic status follows the catch-up task alone; both leave a
    /// wake record.
    private func handle(_ task: BGTask, trigger: WakeTrigger) {
        let isRefresh = trigger == .backgroundRefresh
        let detail = isRefresh ? "refresh" : "catch-up sync"
        let box = TaskBox(task: task)
        let completionGate = BackgroundTaskCompletionGate()
        // Built synchronously so the expiration handler can finish the same wake.
        let wake = WakeContext(trigger: trigger)
        let syncWork = Task { [engine, alsoCatchUp] in
            // iOS schedules processing tasks when the device is idle, which in
            // practice means overnight while it is locked — and HealthKit is
            // unreadable then. Measured over two months on the production
            // device: 156 of these wakes produced 59 samples in total and 154
            // were completely empty. Check once instead of discovering it ~80
            // failed queries later.
            let accessible = await engine.isHealthDataAccessible()
            // A refresh has half a minute for everyone, so the rest starts now.
            async let others: Void = { if isRefresh { await alsoCatchUp(trigger) } }()
            if accessible {
                await engine.registerWake(wake, detail: detail)
                await WakeScope.$current.withValue(wake) {
                    await engine.syncAllEnabled(reason: .incremental)
                }
            } else {
                await engine.registerWake(wake, detail: "\(detail) — device locked, skipped")
            }
            await engine.store.persistNow()
            await others
            if !isRefresh, !Task.isCancelled { await alsoCatchUp(trigger) }
            let outcome: WakeRecord.Outcome = accessible ? .completed : .skippedLocked
            // Final arbitration happens after required persistence. Claim and
            // system completion share one locked, non-suspending operation.
            guard completionGate.claim(performing: {
                // A skipped-because-locked run is still a successful task as far
                // as iOS is concerned; reporting failure would cost us future
                // scheduling opportunities for something that was never our fault.
                box.task.setTaskCompleted(success: true)
            }) else { return }
            if !isRefresh {
                self.updateScheduleStatus {
                    $0.lastCompletedAt = Date()
                    $0.lastOutcome = outcome.rawValue
                }
            }
            // Telemetry is best-effort after the system task is safely released.
            Task { await engine.finishWake(wake, outcome: outcome) }
        }
        task.expirationHandler = { [engine, self] in
            guard completionGate.claim(performing: {
                syncWork.cancel()
                // iOS expects expiration completion promptly. The sync may be
                // stuck in a cancellation-insensitive HealthKit/network await.
                box.task.setTaskCompleted(success: false)
            }) else { return }
            if !isRefresh {
                self.updateScheduleStatus {
                    $0.lastCompletedAt = Date()
                    $0.lastOutcome = WakeRecord.Outcome.expired.rawValue
                }
            }
            Task {
                await engine.finishWake(wake, outcome: .expired)
                await engine.store.persistNow()
            }
        }
    }

    private func updateScheduleStatus(_ update: (inout BackgroundTaskScheduleStatus) -> Void) {
        statusLock.withLock {
            var status = loadScheduleStatus()
            update(&status)
            if let data = try? JSONEncoder.puls.encode(status) {
                UserDefaults.standard.set(data, forKey: Self.statusDefaultsKey)
            }
        }
    }

    private func loadScheduleStatus() -> BackgroundTaskScheduleStatus {
        guard let data = UserDefaults.standard.data(forKey: Self.statusDefaultsKey),
              let status = try? JSONDecoder.puls.decode(BackgroundTaskScheduleStatus.self, from: data)
        else { return BackgroundTaskScheduleStatus() }
        return status
    }

    // MARK: - Continued backfill (iOS 26)

    /// Register the continued-processing handler that runs a user-initiated
    /// backfill with system progress UI, so it survives backgrounding instead of
    /// pausing on suspend. Safe to call any time (continued-processing
    /// registration is exempt from the launch-time requirement).
    @available(iOS 26.0, *)
    public func registerContinuedBackfill() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: backfillTaskIdentifier, using: nil
        ) { [self] task in
            guard let task = task as? BGContinuedProcessingTask else { return }
            handleContinuedBackfill(task)
        }
    }

    /// Submit the backfill as a continued-processing task. The registered handler
    /// performs the sync. Returns false when the system refuses (caller should run
    /// the backfill as a plain foreground task instead).
    ///
    /// - Parameter engine: the engine to run, the scheduler's own by default.
    ///   There is one such task at a time, so the caller must not submit a
    ///   second while one is pending or running.
    @available(iOS 26.0, *)
    public func startContinuedBackfill(engine: HealthSyncEngine? = nil) -> Bool {
        let target = engine ?? self.engine
        return submit(ContinuedRun(engine: target, work: { await target.syncAllEnabled(reason: .backfill) }), within: .seconds(120))
    }

    /// Runs `work`, which syncs with `engine`, as the continued-processing
    /// task, and returns once it ended or ran out of time. False, with nothing
    /// run, when iOS gives no such task now: the caller then does the work
    /// itself.
    @available(iOS 26.0, *)
    public func runContinued(engine: HealthSyncEngine, _ work: @escaping @Sendable () async -> Void) async -> Bool {
        await withCheckedContinuation { continuation in
            let run = ContinuedRun(engine: engine, work: work, ended: { continuation.resume(returning: $0) })
            if !submit(run, within: .seconds(20)) { continuation.resume(returning: false) }
        }
    }

    /// False when another run has the task, or iOS refuses it. One that iOS
    /// accepted and does not start `within` that time is taken back.
    @available(iOS 26.0, *)
    private func submit(_ run: ContinuedRun, within limit: Duration) -> Bool {
        let isFree = continuedRun.withLock { current in
            guard current == nil else { return false }
            current = run
            return true
        }
        guard isFree else { return false }
        let request = BGContinuedProcessingTaskRequest(
            identifier: backfillTaskIdentifier,
            title: String(localized: "Syncing health history", bundle: .module, comment: "Title that iOS shows while the app works in the background"),
            subtitle: String(localized: "Uploading", bundle: .module, comment: "What the app is doing: sending data to a server")
        )
        // .fail (not .queue): the user just tapped the button, so if the system
        // can't run it now we want to fall back to an in-app sync immediately.
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
            Task {
                try? await Task.sleep(for: limit)
                let dropped = self.continuedRun.withLock { current -> ContinuedRun? in
                    guard let waiting = current, waiting.id == run.id, !waiting.hasStarted else { return nil }
                    current = nil
                    return waiting
                }
                guard let dropped else { return }
                BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: self.backfillTaskIdentifier)
                dropped.ended(false)
            }
            return true
        } catch {
            continuedRun.withLock { $0 = nil }
            logger.warning("Continued-processing backfill unavailable: \(error)")
            return false
        }
    }

    /// Runs the continued backfill (`ContinuedRun.work`) under `wake`,
    /// stopping it early once HealthKit reports its database locked and the
    /// device confirms protected data is unavailable: from then on every
    /// remaining type would fail the same way, one query and one warning each.
    /// Stopping is the sweep's ordinary cancellation — at a page boundary,
    /// acked anchors recorded, claims released. Returns whether it stopped
    /// for that reason.
    ///
    /// Not on the protected-data flag alone: it turns false seconds after the
    /// screen locks, while HealthKit's store stays readable for minutes
    /// longer, and a backfill the person started should use that time.
    private static func backfillStoppingWhenLocked(
        engine: HealthSyncEngine, wake: WakeContext, work: @escaping @Sendable () async -> Void
    ) async -> Bool {
        // Subscribed before the sweep starts, so no signal is missed. Every
        // pass that meets `errorDatabaseInaccessible` treats it per type as a
        // non-failure (idle, anchor untouched) and fires this.
        let lockedSignals = await engine.healthDatabaseLockedSignals()
        return await withTaskGroup(of: Bool.self, returning: Bool.self) { group in
            group.addTask {
                await WakeScope.$current.withValue(wake) { await work() }
                return false
            }
            group.addTask {
                for await _ in lockedSignals {
                    let accessible = await engine.isHealthDataAccessible()
                    if !accessible { return true }
                }
                // Cancelled (the sweep finished first) or the engine went away.
                return false
            }
            // Whichever finishes first decides; the other is cancelled and
            // awaited before the group returns.
            let lockedFirst = await group.next() ?? false
            group.cancelAll()
            return lockedFirst
        }
    }

    @available(iOS 26.0, *)
    private struct ContinuedTaskBox: @unchecked Sendable {
        let task: BGContinuedProcessingTask
    }

    @available(iOS 26.0, *)
    private func handleContinuedBackfill(_ task: BGContinuedProcessingTask) {
        // Nothing when it was taken back before iOS started it.
        guard let run = continuedRun.withLock({ current -> ContinuedRun? in
            current?.hasStarted = true
            return current
        }) else {
            task.setTaskCompleted(success: true)
            return
        }
        let release: @Sendable () -> Void = { [continuedRun] in
            continuedRun.withLock { $0 = nil }
            run.ended(true)
        }
        let box = ContinuedTaskBox(task: task)
        let completionGate = BackgroundTaskCompletionGate()
        // The scheduler force-expires tasks whose progress stalls, so report
        // per-type completion while the engine works through the backfill.
        task.progress.totalUnitCount = 1
        // Built synchronously so the expiration handler can finish the same wake.
        let wake = WakeContext(trigger: .backgroundContinued)
        let engine = run.engine

        // Keep the handle outside `syncWork`: expiration must be able to cancel
        // the ticker even when the sync is stuck in a cancellation-insensitive
        // HealthKit/network await.
        let progressTicker = Task {
            while !Task.isCancelled {
                let statuses = await engine.snapshot()
                guard !Task.isCancelled else { break }
                // Two units a type: its recent window, then its whole history.
                // Counting only the second held the bar at zero through the
                // recent-window pass that now opens every backfill — minutes on
                // a heavy account — and a task whose progress stalls is
                // force-expired.
                let total = 2 * max(1, statuses.count)
                let done = statuses.reduce(0) { units, status in
                    let swept = status.activity != .backfilling && status.state.anchorData != nil
                    let recent = swept || status.state.backfillComplete
                        || status.state.recentAnchorData != nil
                    return units + (recent ? 1 : 0) + (swept ? 1 : 0)
                }
                let updated = completionGate.performIfUnclaimed {
                    box.task.progress.totalUnitCount = Int64(total)
                    box.task.progress.completedUnitCount = Int64(min(done, total - 1))
                }
                guard updated else { break }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        let syncWork = Task {
            // As the catch-up task does: a locked device means HealthKit is
            // unreadable, so check once rather than fail every type. The
            // person started this and may have locked the phone straight
            // after; the backfill resumes on the next unlocked run.
            let outcome: WakeRecord.Outcome
            if await engine.isHealthDataAccessible() {
                await engine.registerWake(wake, detail: "continued-processing backfill")
                let lockedMidRun = await BackgroundSyncScheduler.backfillStoppingWhenLocked(
                    engine: engine, wake: wake, work: run.work)
                if lockedMidRun {
                    await engine.eventLog.log(
                        .info, "Continued-processing backfill stopped: the device locked and HealthKit became unreadable — the rest resumes on the next unlocked run")
                }
                outcome = lockedMidRun ? .skippedLocked : .completed
            } else {
                await engine.registerWake(wake, detail: "continued-processing backfill — device locked, skipped")
                outcome = .skippedLocked
            }
            await engine.store.persistNow()
            // Keep final progress, claim, and successful completion in one
            // locked, non-suspending tail after persistence. A lock is still a
            // successful task as far as iOS is concerned (see `handle`).
            guard completionGate.claim(performing: {
                progressTicker.cancel()
                box.task.progress.completedUnitCount = box.task.progress.totalUnitCount
                box.task.setTaskCompleted(success: true)
            }) else { return }
            release()
            Task { await engine.finishWake(wake, outcome: outcome) }
        }
        task.expirationHandler = {
            guard completionGate.claim(performing: {
                syncWork.cancel()
                progressTicker.cancel()
                // Complete synchronously for the same reason as
                // BGProcessingTask: sync cancellation may not be observed.
                box.task.setTaskCompleted(success: false)
            }) else { return }
            release()
            Task {
                await engine.eventLog.log(.warn, "Continued-processing backfill expired — persisting progress for app resume")
                await engine.finishWake(wake, outcome: .expired)
                await engine.store.persistNow()
            }
        }
    }
}
#endif

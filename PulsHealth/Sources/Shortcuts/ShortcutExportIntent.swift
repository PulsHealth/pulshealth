import AppIntents
import os
import PulsHealthSync
import UIKit

/// An action that reads HealthKit and returns files. It runs in the background,
/// and comes to the front only to ask for Health access or when told to.
protocol ShortcutExportIntent: ForegroundContinuableIntent {}

extension ShortcutExportIntent {
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }

    func files(
        for request: ExportRequest, allowsIncomplete: Bool, opensApp: Bool, in app: AppModel
    ) async throws -> [IntentFile] {
        let began = ContinuousClock.now
        try await prepare(request.selection, opensApp: opensApp, in: app)
        return try await withMoreTime(since: began) { progress in
            try await app.exportForShortcut(request, allowsIncomplete: allowsIncomplete, progress: progress)
        }
    }

    /// Health access first: what was never asked for reads as a failure, and
    /// iOS shows its question only over the app. Reading it can take longer than
    /// iOS gives an action, which would end as a timeout, so this ends first and
    /// says what to do.
    func prepare(_ selection: ExportSelection, opensApp: Bool, in app: AppModel) async throws {
        await app.start()
        let asks = await app.healthAccessPending(for: selection)
        guard opensApp || asks else { return }
        if await UIApplication.shared.applicationState != .active {
            do {
                if #available(iOS 26.0, *) {
                    try await continueInForeground(alwaysConfirm: false)
                } else {
                    try await requestToContinueInForeground()
                }
            } catch {
                guard asks else { throw error }
                throw ShortcutProblem(String(localized: "PulsHealth needs your permission to read this data. Run the shortcut once with your iPhone unlocked."))
            }
        }
        guard asks else { return }
        let question = Task { await app.requestHealthAccessForExport(selection: selection) }
        guard await ShortcutTime.wait(for: question, upTo: ShortcutTime.question) else {
            throw ShortcutProblem(String(localized: "Choose in PulsHealth what it may read, then run the shortcut again."))
        }
    }

    /// iOS ends an action after 30 seconds, also with the app open. On iOS 27 it
    /// may ask for more, and iOS shows its progress; before, nothing gives it more
    /// (reporting progress does not), so a longer one is stopped with a reason.
    func withMoreTime(
        since began: ContinuousClock.Instant,
        _ work: @escaping @Sendable (ExportProgressHandler?) async throws -> [IntentFile]
    ) async throws -> [IntentFile] {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *), let long = self as? any LongRunningIntent {
            let steps = ShortcutProgress(long.progress)
            return try await long.performBackgroundTask { try await work { steps.advance($0) } }
        }
        #endif
        return try await withThrowingTaskGroup(of: [IntentFile]?.self) { group in
            group.addTask { try await work(nil) }
            group.addTask {
                try await Task.sleep(until: began + ShortcutTime.limit, clock: .continuous)
                return nil
            }
            defer { group.cancelAll() }
            guard let first = try await group.next(), let files = first else {
                throw ShortcutProblem(String(
                    localized: "This takes longer than iOS allows in the background. Turn on Open PulsHealth in this action, or choose a shorter date range.",
                    comment: "Open PulsHealth is an option of the same Shortcuts action"))
            }
            return files
        }
    }
}

#if compiler(>=6.4)
@available(iOS 27.0, *) extension ExportHealthDataIntent: LongRunningIntent {}
@available(iOS 27.0, *) extension RunSavedExportIntent: LongRunningIntent {}
@available(iOS 27.0, *) extension GetWorkoutIntent: LongRunningIntent {}
#endif

/// iOS looks every few seconds whether a long action still moves, and ends one
/// that does not, or that is full. How much there is to read is unknown, so each
/// step goes a part of the way that is left and never arrives.
final class ShortcutProgress: Sendable {
    private let progress: Progress
    private let steps = OSAllocatedUnfairLock(initialState: 0)

    init(_ progress: Progress) {
        self.progress = progress
        // Otherwise iOS shows the two counts under its progress bar.
        progress.localizedAdditionalDescription = ""
        progress.totalUnitCount = 1_000_000_000_000
    }

    func advance(_ step: ExportProgress) {
        progress.localizedDescription = step.phase.label
        advance()
    }

    /// Half way after 200 steps, and still moving after a million.
    func advance() {
        steps.withLock {
            $0 += 1
            progress.completedUnitCount = Int64(Double(progress.totalUnitCount) * Double($0) / Double($0 + 200))
        }
    }
}

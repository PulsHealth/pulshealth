import AppIntents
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
        try await prepare(request.selection, opensApp: opensApp, in: app)
        return try await withMoreTime { progress in
            try await app.exportForShortcut(request, allowsIncomplete: allowsIncomplete, progress: progress)
        }
    }

    /// Health access first: what was never asked for reads as a failure, and
    /// iOS shows its question only over the app.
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
        if asks { await app.requestHealthAccessForExport(selection: selection) }
    }

    /// iOS ends an action after 30 seconds in the background. From iOS 27 on it
    /// may ask for more, and iOS shows its progress; before, only the open app
    /// has more, so a longer one is stopped with a reason.
    func withMoreTime(
        _ work: @escaping @Sendable (ExportProgressHandler?) async throws -> [IntentFile]
    ) async throws -> [IntentFile] {
        if await UIApplication.shared.applicationState == .active { return try await work(nil) }
        #if compiler(>=6.4)
        if #available(iOS 27.0, *), let long = self as? any LongRunningIntent {
            let steps = ShortcutProgress(long.progress)
            return try await long.performBackgroundTask { try await work { steps.advance($0) } }
        }
        #endif
        return try await withThrowingTaskGroup(of: [IntentFile]?.self) { group in
            group.addTask { try await work(nil) }
            group.addTask {
                try await Task.sleep(for: ShortcutTime.limit)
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

/// iOS ends a long action that reports nothing. How much there is to read is
/// unknown, so each step goes a part of the way that is left.
private final class ShortcutProgress: Sendable {
    private let progress: Progress

    init(_ progress: Progress) {
        self.progress = progress
        progress.totalUnitCount = 10_000
    }

    func advance(_ step: ExportProgress) {
        progress.localizedDescription = step.phase.label
        progress.completedUnitCount += max(1, (progress.totalUnitCount - progress.completedUnitCount) / 100)
    }
}
#endif

import Foundation
import os

/// Lets an export go ahead of syncing: someone is waiting for the file, nobody
/// for the sync. While one runs, each upload waits its turn here for a short
/// while, and since a sweep reads at most a page ahead of its uploads, HealthKit
/// is left to the export too.
///
/// Nothing can hold a sync back for good. An export has to keep showing progress
/// to stay ahead (`lease`), so one that is stuck, or stopped with the app, loses
/// its place by itself. And no upload waits longer than `longestWait`, so a sync
/// goes on slowly instead of not at all, which also keeps iOS from ending a
/// continued-processing backfill as stalled. An upload that waits has sent
/// nothing, and its anchor has not moved.
final class ExportPriority: Sendable {
    static let shared = ExportPriority()

    /// How long an export stays ahead after its last sign of progress.
    let lease: Duration
    /// The longest a single upload waits.
    let longestWait: Duration
    private let aheadUntil = OSAllocatedUnfairLock<ContinuousClock.Instant?>(initialState: nil)

    init(lease: Duration = .seconds(15), longestWait: Duration = .seconds(10)) {
        self.lease = lease
        self.longestWait = longestWait
    }

    var isExportAhead: Bool {
        aheadUntil.withLock { $0.map { $0 > .now } ?? false }
    }

    /// At an export's start, and with everything it reports.
    func exportMadeProgress() {
        let until = ContinuousClock.now + lease
        aheadUntil.withLock { $0 = until }
    }

    /// However an export ended. Another one still running takes its place back
    /// with its next progress.
    func exportEnded() {
        aheadUntil.withLock { $0 = nil }
    }

    /// Before an upload of a sync. Throws only when the sync is cancelled.
    func waitForTurn() async throws {
        let end = ContinuousClock.now + longestWait
        while isExportAhead, ContinuousClock.now < end {
            try await Task.sleep(for: .milliseconds(100))
        }
    }
}

import Foundation
import Testing

@testable import PulsHealthSync

/// An export goes ahead of syncing, and can never hold it back for good.
@Suite struct ExportPriorityTests {
    @Test func nothingWaitsWithoutAnExport() async throws {
        let priority = ExportPriority(lease: .seconds(60), longestWait: .seconds(60))
        #expect(!priority.isExportAhead)
        try await priority.waitForTurn()
    }

    @Test func anUploadGoesOnWhenTheExportEnds() async throws {
        let priority = ExportPriority(lease: .seconds(600), longestWait: .seconds(600))
        priority.exportMadeProgress()
        #expect(priority.isExportAhead)
        let upload = Task { try await priority.waitForTurn() }
        priority.exportEnded()
        try await upload.value
        #expect(!priority.isExportAhead)
    }

    /// Stuck, or stopped together with the app: it never says that it ended.
    @Test func anExportWithoutProgressLosesItsPlace() async throws {
        let priority = ExportPriority(lease: .milliseconds(50), longestWait: .seconds(600))
        priority.exportMadeProgress()
        try await priority.waitForTurn()
        #expect(!priority.isExportAhead)
    }

    @Test func anUploadWaitsOnlySoLongForALongExport() async throws {
        let priority = ExportPriority(lease: .seconds(600), longestWait: .milliseconds(50))
        priority.exportMadeProgress()
        try await priority.waitForTurn()
        #expect(priority.isExportAhead)
    }

    @Test func aCancelledSyncStopsWaiting() async {
        let priority = ExportPriority(lease: .seconds(600), longestWait: .seconds(600))
        priority.exportMadeProgress()
        let upload = Task { try await priority.waitForTurn() }
        upload.cancel()
        await #expect(throws: CancellationError.self) { try await upload.value }
    }

    /// The wait is over before anything is sent, and a wake HealthKit waits for
    /// does not take part.
    @Test func onlyAnUploadHealthKitDoesNotWaitForTakesItsTurn() async throws {
        let host = "\(UUID().uuidString.lowercased()).test"
        let sent = Counter()
        MockURLProtocol.register(host: host) { _ in
            sent.add()
            return .http(200, Data())
        }
        let turns = Counter()
        var transport = HTTPSyncTransport(
            baseURL: URL(string: "https://\(host)")!, authToken: "secret", session: MockURLProtocol.session())
        transport.waitForTurn = {
            #expect(sent.value == 0)
            turns.add()
        }
        let batch = SyncBatch(deviceID: "d", type: "t", reason: .incremental, samples: [], deletions: [])
        _ = try await transport.upload(batch)
        #expect(turns.value == 1)
        #expect(sent.value == 1)

        let wake = WakeContext(trigger: .observer)
        _ = try await WakeScope.$current.withValue(wake) { try await transport.upload(batch) }
        #expect(turns.value == 1)
        #expect(sent.value == 2)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func add() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}

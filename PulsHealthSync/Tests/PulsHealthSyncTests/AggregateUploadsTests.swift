import Foundation
import Testing
@testable import PulsHealthSync

/// Series that are ready together share a request, and each one hears only of
/// its own rows: a watermark advances on that answer.
@Suite struct AggregateUploadsTests {
    private actor Server: SyncTransport {
        /// A type the server refuses, with the status it answers.
        let refused: String?
        let status: Int
        private(set) var batches: [[String]] = []
        private(set) var peak = 0
        private var inFlight = 0

        init(refusing refused: String? = nil, with status: Int = 400) {
            self.refused = refused
            self.status = status
        }

        func upload(_ batch: SyncBatch) async throws -> UploadResult {
            inFlight += 1
            peak = max(peak, inFlight)
            defer { inFlight -= 1 }
            batches.append(batch.aggregates.map(\.type))
            try await Task.sleep(for: .milliseconds(200))
            if let refused, batch.aggregates.contains(where: { $0.type == refused }) {
                throw TransportError.serverError(status: status, body: "no")
            }
            return UploadResult(bytesSent: 10 * batch.aggregates.count, duration: 0.2)
        }
    }

    private func send(
        _ type: String, rows: Int = 7, through uploads: AggregateUploads, to server: Server
    ) async throws -> Int {
        let config = AggregateConfig(typeIdentifier: type, function: .sum, intervalValue: 1, intervalUnit: .day)
        let start = Date(timeIntervalSince1970: 1_797_900_000)
        return try await uploads.send(
            (0..<rows).map {
                AggregateSampleRow(
                    type: type, function: .sum, intervalValue: 1, intervalUnit: .day, deviceFilter: .all,
                    bucketStart: start.addingTimeInterval(Double($0) * 86_400),
                    bucketEnd: start.addingTimeInterval(Double($0 + 1) * 86_400), value: 1, unit: "count")
            },
            of: config, reason: .incremental, deviceID: "d", transport: server)
    }

    /// Whether each type's rows were acknowledged.
    private func sendAll(_ types: [String], through uploads: AggregateUploads, to server: Server) async -> [String: Bool] {
        await withTaskGroup(of: (String, Bool).self) { group in
            for type in types {
                group.addTask { (type, (try? await self.send(type, through: uploads, to: server)) == 70) }
            }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }

    @Test func seriesThatAreReadyTogetherShareARequest() async {
        let server = Server()
        let types = (0..<40).map { "t\($0)" }
        let acked = await sendAll(types, through: AggregateUploads(), to: server)
        #expect(acked.count == 40 && acked.values.allSatisfy { $0 })
        let batches = await server.batches
        #expect(batches.count < 20, "\(batches.count) requests")
        #expect(await server.peak <= AggregateUploads.maxInFlight)
        #expect(batches.allSatisfy { $0.count <= AggregateUploads.maxRows })
        // Each row once.
        #expect(batches.flatMap { $0 }.count == 40 * 7)
    }

    @Test func aRefusedSeriesDoesNotTakeTheOthersWithIt() async {
        let server = Server(refusing: "t7")
        let acked = await sendAll((0..<20).map { "t\($0)" }, through: AggregateUploads(), to: server)
        #expect(acked.filter { !$0.value }.map(\.key) == ["t7"])
    }

    /// A server that is down is not asked again for each series.
    @Test func anOutageFailsTheWholeRequestOnce() async {
        let server = Server(refusing: "t7", with: 503)
        let acked = await sendAll((0..<20).map { "t\($0)" }, through: AggregateUploads(), to: server)
        #expect(acked["t7"] == false)
        #expect(await server.batches.filter { $0.contains("t7") }.count == 1)
    }

    @Test func aWholeHistoryGoesByItself() async throws {
        let server = Server()
        #expect(try await send("t", rows: 1_500, through: AggregateUploads(), to: server) == 15_000)
        #expect(await server.batches.map(\.count) == [1_500])
    }

    /// The run that carries the rows of another is cancelled: the other one
    /// sends its rows again, and the slot is free afterwards.
    @Test func aCancelledRunTakesNoOtherWithIt() async throws {
        let server = Server()
        let uploads = AggregateUploads()
        let runs = (0..<6).map { index in Task { try await send("t\(index)", through: uploads, to: server) } }
        try await Task.sleep(for: .milliseconds(50))
        for run in runs.prefix(3) { run.cancel() }
        for run in runs.dropFirst(3) { #expect(try await run.value == 70) }
        for run in runs.prefix(3) { _ = try? await run.value }
        #expect(try await send("last", through: uploads, to: server) == 70)
    }
}

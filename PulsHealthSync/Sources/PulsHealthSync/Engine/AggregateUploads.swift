import Foundation

/// Lets aggregate series that are computed at the same time share an upload.
///
/// A run of the daily totals is one small query a series, and used to be one
/// request a series too: over three days in December 2026 they were 87% of
/// all uploads in observer wakes, with a median of 7 buckets each. The cost is
/// the request, not the rows, as `MergedSync` found for raw samples.
///
/// Nothing waits for company. A series that finds a slot free uploads at once,
/// and those that finish computing meanwhile go together in the next request.
/// Each caller returns only once the server has acknowledged its own rows, so a
/// watermark still advances only after that.
actor AggregateUploads {
    /// Requests under way at once.
    static let maxInFlight = 2
    /// Rows in one request. A chunk is never split; one that fills more than
    /// half of this goes by itself, without waiting for a slot.
    static let maxRows = AggregateSchedule.maxBucketsPerChunk

    private enum Outcome {
        case sent(bytes: Int)
        case failed(any Error)
        /// The slot is free and this one is next: upload what is waiting.
        case lead
    }

    private struct Entry {
        let id = UUID()
        let rows: [AggregateSampleRow]
        let type: String
        let series: String
        let reason: SyncReason
    }

    private var waiting: [Entry] = []
    private var continuations: [UUID: CheckedContinuation<Outcome, Never>] = [:]
    private var inFlight = 0

    /// Uploads `rows`, perhaps with others', and returns its share of the
    /// bytes. Throws what the upload threw.
    func send(
        _ rows: [AggregateSampleRow], of config: AggregateConfig, reason: SyncReason,
        deviceID: String, transport: any SyncTransport
    ) async throws -> Int {
        // Big enough to be worth its own request: a series' whole history.
        guard rows.count <= Self.maxRows / 2 else {
            return try await transport.upload(SyncBatch(
                deviceID: deviceID, type: config.typeIdentifier, reason: reason,
                samples: [], deletions: [], aggregates: rows)).bytesSent
        }
        while true {
            try Task.checkCancellation()
            let entry = Entry(rows: rows, type: config.typeIdentifier, series: config.seriesIdentity, reason: reason)
            waiting.append(entry)
            var outcome = Outcome.lead
            if inFlight < Self.maxInFlight {
                inFlight += 1
            } else {
                outcome = await withCheckedContinuation { continuations[entry.id] = $0 }
            }
            if case .lead = outcome {
                outcome = await lead(entry, deviceID: deviceID, transport: transport)
            }
            switch outcome {
            case .sent(let bytes): return bytes
            // The run that carried these rows was cancelled, not this one.
            case .failed(let error) where error is CancellationError && !Task.isCancelled: continue
            case .failed(let error): throw error
            case .lead: continue
            }
        }
    }

    /// Uploads `entry` with whatever else is waiting, in the caller's task, so
    /// that cancelling the caller cancels the request. Then hands on the slot.
    private func lead(_ entry: Entry, deviceID: String, transport: any SyncTransport) async -> Outcome {
        let pack = take(with: entry)
        var outcomes = await upload(pack, deviceID: deviceID, transport: transport)
        let own = outcomes.removeValue(forKey: entry.id) ?? .failed(CancellationError())
        for (id, outcome) in outcomes { continuations.removeValue(forKey: id)?.resume(returning: outcome) }
        if let next = waiting.first(where: { continuations[$0.id] != nil }),
           let continuation = continuations.removeValue(forKey: next.id) {
            continuation.resume(returning: .lead)
        } else {
            inFlight -= 1
        }
        return own
    }

    /// `entry` and those waiting, up to `maxRows`. One reason a request, which
    /// its header names, and one chunk a series: the server refuses the same
    /// bucket twice in a request.
    private func take(with entry: Entry) -> [Entry] {
        var pack = [entry]
        var series: Set<String> = [entry.series]
        var rows = entry.rows.count
        for other in waiting where other.id != entry.id && other.reason == entry.reason {
            // One without a continuation leads an upload of its own.
            guard continuations[other.id] != nil, rows + other.rows.count <= Self.maxRows,
                  series.insert(other.series).inserted else { continue }
            pack.append(other)
            rows += other.rows.count
        }
        let taken = Set(pack.map(\.id))
        waiting.removeAll { taken.contains($0.id) }
        return pack
    }

    private func upload(
        _ pack: [Entry], deviceID: String, transport: any SyncTransport
    ) async -> [UUID: Outcome] {
        do {
            let rows = pack.flatMap(\.rows)
            let result = try await transport.upload(SyncBatch(
                deviceID: deviceID,
                // A label only, as in a merged raw upload.
                type: pack.max { $0.rows.count < $1.rows.count }?.type ?? pack[0].type,
                reason: pack[0].reason, samples: [], deletions: [], aggregates: rows))
            return Dictionary(uniqueKeysWithValues: pack.map {
                ($0.id, .sent(bytes: result.bytesSent * $0.rows.count / max(1, rows.count)))
            })
        } catch {
            // Refused for what is in it: find out which series it was, so that
            // it does not hold the others back.
            if pack.count > 1, case .serverError(let status, _)? = error as? TransportError,
               [400, 413, 422].contains(status) {
                var outcomes: [UUID: Outcome] = [:]
                for entry in pack {
                    outcomes.merge(await upload([entry], deviceID: deviceID, transport: transport)) { $1 }
                }
                return outcomes
            }
            return Dictionary(uniqueKeysWithValues: pack.map { ($0.id, .failed(error)) })
        }
    }
}

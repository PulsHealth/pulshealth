import CryptoKit
import Foundation

/// Sends one copy of the chosen Health data to a Puls Sync server, and keeps
/// nothing.
///
/// It is an export with a server where the files would be: the same throwaway
/// `HealthSyncEngine`, phases and completion checks as `HealthExporter`, and
/// for the same reason. Anchors and watermarks advance on every acknowledged
/// upload, so sending through the app's engine would record these samples as
/// delivered to the person's own database. This engine has its own state, log
/// and wake log in a directory of its own, an in-memory token store, a device
/// ID of its own, no profile and no observers. No sample is written to disk.
///
/// `send` may be called again after it stopped: the engine kept its place, so
/// it goes on from the last page the server acknowledged. `discard` ends it.
public actor OneTimeSender {
    /// How much of one type the server has acknowledged.
    public struct Count: Sendable, Equatable {
        /// Readings, workouts or days of rings, sent as they were recorded.
        public var records = 0
        /// Days that had a daily value.
        public var days = 0
        /// Values of the other periods: hours, weeks and months.
        public var values = 0
        public init(records: Int = 0, days: Int = 0, values: Int = 0) {
            self.records = records
            self.days = days
            self.values = values
        }
    }

    public struct Result: Sendable, Equatable {
        /// By type identifier. A type without an entry had nothing to send,
        /// or iOS did not let the app read it: HealthKit does not say which.
        public var counts: [String: Count]
        /// What could not be read to the end.
        public var issues: [ExportIssue]
        /// Types iOS lets the app read from a later date than was asked for.
        public var limitedHistory: [String: Date]

        public init(
            counts: [String: Count], issues: [ExportIssue] = [], limitedHistory: [String: Date] = [:]
        ) {
            self.counts = counts
            self.issues = issues
            self.limitedHistory = limitedHistory
        }
    }

    /// Everything a sender writes lives under here until `discard`, and
    /// `removeAll` clears what a crash left behind.
    static var root: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("PulsHealthCopies", isDirectory: true)
    }

    /// Call at launch, before any sender exists.
    public static func removeAll() {
        try? FileManager.default.removeItem(at: root)
    }

    private let server: PairingPayload
    private let request: ExportRequest
    private let session: URLSession?
    private let directory: URL
    private let engine: HealthSyncEngine
    private let transport: OneTimeTransport
    private var config: SyncConfiguration?
    private var alignmentIssues: [ExportIssue] = []

    /// - Parameters:
    ///   - dates: whole local days, `[start, end)`.
    ///   - phoneID: something only this phone knows. With it, a link opened
    ///     again is the same device to its server, which may keep a link to the
    ///     first device that used it. Without it, each copy is a new one.
    public init(
        to server: PairingPayload, selection: SetupSelection, dates: Range<Date>,
        phoneID: String? = nil, session: URLSession? = nil
    ) {
        self.server = server
        self.session = session
        request = Self.exportRequest(server: server, selection: selection, dates: dates)
        directory = Self.root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        engine = HealthSyncEngine(
            store: SyncStateStore(
                directory: directory, tokenStore: InMemoryTokenStore(),
                deviceID: phoneID.map { Self.deviceID(phoneID: $0, token: server.token) }),
            eventLog: SyncEventLog(directory: directory),
            wakeLog: WakeLog(directory: directory),
            recentWindowFirst: false,
            readEnd: dates.upperBound)
        transport = OneTimeTransport(HTTPSyncTransport(
            baseURL: server.serverURL, authToken: server.token, userID: server.userID, session: session))
    }

    /// Another one for every link, so that two servers can't tell from it that
    /// they hear from the same phone.
    static func deviceID(phoneID: String, token: String) -> String {
        let hash = SHA256.hash(data: Data("\(phoneID)\n\(token)".utf8))
        return hash.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    static func exportRequest(
        server: PairingPayload, selection: SetupSelection, dates: Range<Date>
    ) -> ExportRequest {
        ExportRequest(
            selection: selection.exportSelection,
            configuration: SyncConfiguration(startDate: dates.lowerBound, userID: server.userID),
            startDate: dates.lowerBound, endDate: dates.upperBound, format: .jsonl)
    }

    /// Asks the server whether it takes the link. Sends no health data.
    public func testConnection() async -> ConnectionTestResult {
        await ConnectionTester(
            baseURL: server.serverURL, authToken: server.token, userID: server.userID,
            deviceID: engine.store.deviceID, session: session).run()
    }

    /// Sends everything not yet acknowledged. Request Health access first.
    ///
    /// - Throws: `CancellationError`, a `TransportError` as soon as one upload
    ///   fails for good, or `HealthExportError` when Health cannot be read.
    public func send(progress: (@Sendable (Int) -> Void)? = nil) async throws -> Result {
        guard await engine.isHealthDataAccessible() else { throw HealthExportError.deviceLocked }
        let config = try await prepare()
        await transport.begin(progress: progress)
        let collector = await ExportEventCollector.start(on: engine.eventLog)
        do {
            try await HealthExporter.sweep(engine: engine, config: config) { [transport] phase in
                try Task.checkCancellation()
                if let failure = await transport.failure { throw failure }
                if let phase { await collector.mark(phase) }
            }
        } catch {
            collector.cancel()
            throw error
        }
        let events = await collector.finish()
        let readable = await engine.currentReadableHistory(for: config.observedTypeIdentifiers)
        var issues = alignmentIssues + ExportPlan.failures(
            config: config, outcome: await HealthExporter.outcome(of: engine, config: config), events: events)
        for (type, count) in await engine.unmappableSampleCounts.sorted(by: { $0.key < $1.key }) {
            issues.append(ExportIssue(
                type: type, LocalizedStringResource("\(count) readings could not be converted", bundle: .package)))
        }
        if readable == nil {
            issues.append(ExportIssue(LocalizedStringResource(
                "iOS could not say how much Health history PulsHealth may read, so this copy may start later than the dates above",
                bundle: .package)))
        }
        return Result(
            counts: await transport.counts, issues: issues,
            limitedHistory: ExportPlan.limitedHistory(readable ?? [:], exportStart: config.startDate))
    }

    /// What the server has acknowledged so far, a stopped run's included.
    public var counts: [String: Count] {
        get async { await transport.counts }
    }

    /// Forgets the engine's place and deletes its files.
    public func discard() async {
        await engine.setTransport(nil)
        // The store debounces its writes; let one land before the delete.
        await engine.store.persistNow()
        try? FileManager.default.removeItem(at: directory)
    }

    /// Configures the engine, once: configuring it again would lose its place.
    private func prepare() async throws -> SyncConfiguration {
        if let config { return config }
        var config = ExportPlan.configuration(for: request)
        let aligned = try await HealthExporter.alignAggregates(
            config.aggregates, request: request, exportStart: config.startDate, engine: engine)
        config.aggregates = aligned.configs
        alignmentIssues = aligned.issues
        await engine.configure(config)
        await engine.setTransport(transport)
        self.config = config
        return config
    }
}

extension SetupSelection {
    /// The same request in an export's terms. Also what Health access has to
    /// be asked for (`ExportSelection.readAuthorizationIdentifiers`).
    public var exportSelection: ExportSelection {
        ExportSelection(
            types: rawTypes,
            aggregates: series,
            includeWorkoutRoutes: includesRoutes,
            includeWorkoutEnhancedData: includesEnhancedWorkouts)
    }
}

/// The way out of a one-time copy: a copy's batches hold the chosen data and
/// nothing else, and are counted once the server has acknowledged them.
actor OneTimeTransport: SyncTransport {
    private let base: any SyncTransport
    private var progress: (@Sendable (Int) -> Void)?
    /// The first upload that failed for good. Every later one fails with it at
    /// once, so a dead server ends the run instead of each type retrying it.
    private(set) var failure: TransportError?
    private var records: [String: Int] = [:]
    /// Sets, because a resumed run computes some days again.
    private var days: [String: Set<Date>] = [:]
    private var values: [String: Set<String>] = [:]
    private var ringDays: Set<Date> = []

    init(_ base: any SyncTransport) { self.base = base }

    func begin(progress: (@Sendable (Int) -> Void)?) {
        self.progress = progress
        failure = nil
    }

    var counts: [String: OneTimeSender.Count] {
        var counts: [String: OneTimeSender.Count] = [:]
        for (type, count) in records { counts[type, default: .init()].records = count }
        for (type, dates) in days { counts[type, default: .init()].days = dates.count }
        for (type, keys) in values { counts[type, default: .init()].values = keys.count }
        if !ringDays.isEmpty {
            counts[HealthTypeCatalog.activitySummaryIdentifier, default: .init()].records = ringDays.count
        }
        return counts
    }

    func upload(_ batch: SyncBatch) async throws -> UploadResult {
        try Task.checkCancellation()
        if let failure { throw failure }
        var batch = batch
        // Anchored reads also report samples that were deleted from Health.
        // The server never had them from this link, and nobody agreed to it.
        batch.deletions = []
        batch.profile = nil
        guard !batch.isEmpty else { return UploadResult(bytesSent: 0, duration: 0) }
        let result: UploadResult
        do {
            result = try await base.upload(batch)
        } catch let error as TransportError {
            if failure == nil { failure = error }
            throw error
        }
        for sample in batch.samples { records[sample.type, default: 0] += 1 }
        for row in batch.aggregates where row.value != nil {
            if row.intervalUnit == .day {
                days[row.type, default: []].insert(row.bucketStart)
            } else {
                values[row.type, default: []].insert(
                    "\(row.function)|\(row.intervalUnit)|\(row.deviceFilter)|\(row.bucketStart.timeIntervalSince1970)")
            }
        }
        for row in batch.activitySummaries { ringDays.insert(row.date) }
        progress?(counts.values.reduce(0) { $0 + $1.records + $1.days + $1.values })
        return result
    }
}

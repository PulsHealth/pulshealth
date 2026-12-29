import Foundation
import HealthKit
import os

/// One connection to a business: a sync engine of its own that sends to the
/// business's server, and the check-ins that tell PulsHealth how much was sent.
///
/// It shares nothing with the app's own sync. The engine has its own state,
/// log and anchors in `directory`, so the same reading is sent to a person's
/// own server and to a business independently, and stopping one leaves the
/// other alone. Uploads go through `upload`, which lets out only what the
/// person agreed to (`MemberRecord.trimmed`).
public actor MemberSync {
    /// What a check-in says about the app and the iPhone.
    public struct Facts: Sendable {
        public var appVersion: String
        public var iosVersion: String
        public var backgroundRefresh: Bool
        public init(appVersion: String, iosVersion: String, backgroundRefresh: Bool) {
            self.appVersion = appVersion
            self.iosVersion = iosVersion
            self.backgroundRefresh = backgroundRefresh
        }
    }

    /// A long first upload checks in this often on its way.
    static let checkInInterval: TimeInterval = 600
    /// Before an upload, PulsHealth is asked this often whether to go on.
    static let askInterval: TimeInterval = 60
    /// An upload waits this long for the answer. A wake has half a minute.
    static let askTimeout: TimeInterval = 5

    public private(set) var record: MemberRecord
    private let directory: URL
    private let memberToken: any TokenStore
    private let serverToken: any TokenStore
    private let client: MemberClient
    private let uploads: URLSession
    private let facts: @Sendable () async -> Facts
    private let accessPolicy: @Sendable () async -> SyncAccessPolicy
    private let onChange: @Sendable (MemberRecord) -> Void
    /// Whether this app shows messages and surveys. One that does not leaves
    /// them on the server.
    private let receivesInbox: Bool
    /// Whether Health has any reading of a type since a date; nil when it
    /// could not be asked.
    private let hasReadings: @Sendable (String, Date?) async -> Bool?
    /// What happened lately, for the surveys that wait for something.
    private let recentHealth: @Sendable ([MemberSurvey.When]) async -> RecentHealth?

    private var engine: HealthSyncEngine?
    private var isStarting = false
    private var isSyncing = false
    private var isCheckingIn = false
    private var isDelivering = false
    private var lastAsked: Date

    /// - Parameters:
    ///   - hasReadings: a test's stand-in for asking HealthKit.
    ///   - recentHealth: the same.
    public init(
        record: MemberRecord, directory: URL, memberToken: any TokenStore, serverToken: any TokenStore,
        client: MemberClient, facts: @escaping @Sendable () async -> Facts,
        accessPolicy: @escaping @Sendable () async -> SyncAccessPolicy,
        receivesInbox: Bool = false,
        hasReadings: (@Sendable (String, Date?) async -> Bool?)? = nil,
        recentHealth: (@Sendable ([MemberSurvey.When]) async -> RecentHealth?)? = nil,
        onChange: @escaping @Sendable (MemberRecord) -> Void
    ) {
        self.record = record
        lastAsked = record.joinedAt
        self.directory = directory
        self.memberToken = memberToken
        self.serverToken = serverToken
        self.client = client
        let configuration = client.session.configuration
        configuration.timeoutIntervalForRequest = 60
        uploads = URLSession(configuration: configuration)
        self.facts = facts
        self.accessPolicy = accessPolicy
        self.hasReadings = hasReadings ?? Self.healthHasReadings
        self.recentHealth = recentHealth ?? { await RecentHealth.read(for: $0) }
        self.onChange = onChange
        self.receivesInbox = receivesInbox
    }

    // MARK: - Joining, and coming back after a launch

    public static func join(
        _ application: MemberApplication, client: MemberClient,
        memberToken: any TokenStore, serverToken: any TokenStore, in directory: URL
    ) async throws -> MemberRecord {
        let invitation = application.invitation
        let missing = invitation.collection.items.filter { !$0.isAvailable }.map(\.key)
        let answer = try await client.join(application.code, MemberClient.JoinRequest(
            installId: application.id, consentVersion: invitation.consentVersion, adult: true,
            name: invitation.asksForName ? application.knownAs : nil,
            email: application.email, code: invitation.asksForCode ? application.knownAs : nil,
            selection: application.selection, unavailable: missing.isEmpty ? nil : missing))
        // An earlier try may have got through with something that has been
        // switched off since, and the server keeps the first one's choice.
        var connection = answer.connection
        let selection = connection.agreed.filter(application.selection.contains)
        if Set(selection) != Set(connection.selection) {
            connection = try await client.select(selection, token: answer.token)
        }
        try memberToken.setToken(answer.token)
        // Empty until the business has approved this person.
        try serverToken.setToken(connection.server.token.isEmpty ? nil : connection.server.token)
        let record = MemberRecord(application, connection: connection)
        try save(record, in: directory)
        return record
    }

    private static func file(in directory: URL) -> URL { directory.appendingPathComponent("connection.json") }

    private static func save(_ record: MemberRecord, in directory: URL) throws {
        ProtectedStateFile.prepareDirectory(directory)
        try ProtectedStateFile.write(JSONEncoder.puls.encode(record), to: file(in: directory))
    }

    /// Nil when nothing is saved there. Throws when something is, and it can't
    /// be read: before the first unlock after a restart, for one.
    public static func load(from directory: URL) throws -> MemberRecord? {
        switch ProtectedStateFile.read(file(in: directory)) {
        case .missing: nil
        case .unreadable(let error): throw error
        case .data(let data): try JSONDecoder.puls.decode(MemberRecord.self, from: data)
        }
    }

    private func update(_ change: (inout MemberRecord) -> Void) {
        var next = record
        change(&next)
        next.silentSince = next.silent.isEmpty ? nil : next.silentSince ?? Date()
        guard next != record else { return }
        record = next
        // A write that fails leaves the older file: more is then counted or
        // sent again, which the server takes as a repeat. Nothing is lost.
        try? Self.save(record, in: directory)
        onChange(record)
    }

    // MARK: - The engine

    /// Starts sending in the background, if this connection should.
    public func start() async {
        guard record.isSending(), engine == nil, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        let folder = directory.appendingPathComponent("sync", isDirectory: true)
        let store = SyncStateStore(directory: folder, tokenStore: InMemoryTokenStore())
        guard !store.isReadOnly else { return }
        let engine = HealthSyncEngine(
            store: store, eventLog: SyncEventLog(directory: folder), wakeLog: WakeLog(directory: folder),
            // Each reading goes once, or the business would see it counted twice.
            recentWindowFirst: false, readEnd: record.readEnd,
            accessPolicy: { [weak self] in await self?.policy() ?? .free })
        await configure(store)
        await engine.setTransport(MemberUploads(sync: self))
        guard record.isSending() else { return }
        self.engine = engine
        if !record.invitation.isOnce { await engine.startObserving() }
    }

    private func stop() async {
        guard let engine else { return }
        self.engine = nil
        await engine.stopObserving()
        await engine.setTransport(nil)
        await engine.store.persistNow()
    }

    private func policy() async -> SyncAccessPolicy {
        record.isCovered ? .unrestricted : await accessPolicy()
    }

    static func configuration(_ current: SyncConfiguration, for record: MemberRecord) -> SyncConfiguration {
        var config = current
        record.selection.apply(to: &config, keepingSeries: true)
        config.startDate = record.connection.historyStart ?? ExportPlan.allTimeFloor
        if record.connection.historyStart == nil {
            // Every day since the Health app came out, not since 1900: an empty
            // day is a line of its own.
            let start = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2014, month: 1, day: 1).date
            for index in config.aggregates.indices { config.aggregates[index].startDate = start }
        }
        // The store must not take this for one of the person's own servers.
        config.serverURL = nil
        config.authToken = nil
        config.userID = record.connection.server.user
        return config
    }

    private func configure(_ store: SyncStateStore) async {
        await store.setConfiguration(Self.configuration(await store.configuration, for: record))
        await store.persistNow()
    }

    /// Sends what is new, then checks in. The first time that is everything
    /// since the date the invitation names. `trigger` is what gave the app the
    /// time; a caller with a wake of its own runs this inside it.
    public func sync(trigger: WakeTrigger = .foreground) async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        if receivesInbox {
            // Before the readings, which can take minutes the first time.
            await ask()
            // Whoever joined just now is not asked about, and has an inbox too.
            if let token = try? memberToken.token() { await refreshInbox(token: token) }
            await noticeEvents()
            await deliverAnswers()
        }
        if record.isSending() { await start() } else { await stop() }
        guard let engine else {
            await checkIn()
            return
        }
        let reason: SyncReason = record.hasCaughtUp ? .incremental : .backfill
        if WakeScope.current == nil {
            let wake = await engine.beginWake(trigger, detail: "sharing")
            await WakeScope.$current.withValue(wake) { await engine.syncAllEnabled(reason: reason) }
            await engine.finishWake(wake, outcome: Task.isCancelled ? .expired : .completed)
        } else {
            await engine.syncAllEnabled(reason: reason)
        }
        await engine.store.persistNow()
        guard !Task.isCancelled else { return }
        let isComplete = await hasNothingLeft(engine)
        if isComplete { update { $0.hasCaughtUp = true } }
        await checkIn(asksHealth: true, finished: isComplete && record.invitation.isOnce)
    }

    /// The engine of a first copy that is still to be sent, for the long
    /// background time iOS 26 gives one (`BackgroundSyncScheduler.runContinued`).
    public func engineForFirstCopy() async -> HealthSyncEngine? {
        guard !record.hasCaughtUp, record.isSending(), record.serverError == nil else { return nil }
        await start()
        return engine
    }

    private func hasNothingLeft(_ engine: HealthSyncEngine) async -> Bool {
        guard record.serverError == nil, await engine.isHealthDataAccessible() else { return false }
        let config = await engine.store.configuration
        return ExportPlan.failures(
            config: config, outcome: await HealthExporter.outcome(of: engine, config: config), events: []).isEmpty
    }

    // MARK: - Uploads

    func upload(_ batch: SyncBatch) async throws -> UploadResult {
        if record.isSending() { await ask() }
        guard record.isSending() else { throw CancellationError() }
        let batch = record.trimmed(batch)
        guard !batch.isEmpty else { return UploadResult(bytesSent: 0, duration: 0) }
        let result: UploadResult
        do {
            result = try await send(batch)
        } catch let error as TransportError {
            let reason = Self.reason(error)
            update { $0.serverError = reason }
            // The business may have replaced its key. A check-in answers with
            // the new token, so ask before giving up on the old one.
            guard reason == "unauthorized", let old = try? serverToken.token() else { throw error }
            await checkIn()
            guard record.isSending(), let new = try? serverToken.token(), new != old else { throw error }
            result = try await send(batch)
        }
        update {
            $0.serverError = nil
            $0.count(batch, bytes: result.bytesSent)
        }
        // HealthKit started the app for a workout: this may be the only chance
        // to ask how it was. The first copy is about the past.
        if record.hasCaughtUp, !batch.samples.isEmpty { await noticeEvents() }
        // In the background this may be all the time there is. Not after the end
        // date, when the answer would stop the last readings on their way.
        if record.lastCheckIn.map({ Date().timeIntervalSince($0) > Self.checkInInterval }) ?? true,
           record.connection.endsAt.map({ Date() < $0 }) ?? true {
            await checkIn()
        }
        return result
    }

    /// The business may have paused or removed this person meanwhile, and what
    /// is about to go is then not meant for it any more. Without an answer the
    /// upload goes on: PulsHealth being away stops nobody's data.
    private func ask(every interval: TimeInterval = MemberSync.askInterval) async {
        guard record.phase == .active, !isCheckingIn, abs(lastAsked.timeIntervalSinceNow) > interval,
              let token = try? memberToken.token() else { return }
        isCheckingIn = true
        lastAsked = Date()
        do {
            await take(try await client.connection(token: token, timeout: Self.askTimeout))
            await refreshInbox(token: token)
        } catch { await take(error) }
        isCheckingIn = false
        // What the person changed while the answer was on its way.
        if record.change != nil || record.untoldSelection != nil { await checkIn() }
    }

    private func send(_ batch: SyncBatch) async throws -> UploadResult {
        guard let token = try serverToken.token(), !token.isEmpty else { throw TransportError.notConfigured }
        let server = record.connection.server
        var http = HTTPSyncTransport(baseURL: server.url, authToken: token, userID: server.user, session: uploads)
        http.waitForTurn = { try await ExportPriority.shared.waitForTurn() }
        return try await http.upload(batch.withIDs(for: server.user))
    }

    static func reason(_ error: TransportError) -> String {
        switch error {
        case .serverError(status: 401, body: _), .serverError(status: 403, body: _): "unauthorized"
        case .network: "unreachable"
        default: "error"
        }
    }

    // MARK: - Checking in

    /// Tells PulsHealth what was sent, and takes its answer: a new token, a
    /// pause, the end. Nothing is lost when it fails; the next one says it.
    public func checkIn(asksHealth: Bool = false, finished: Bool = false) async {
        guard record.phase == .active || record.phase == .planEnded, !isCheckingIn,
              let token = try? memberToken.token() else { return }
        isCheckingIn = true
        defer { isCheckingIn = false }
        do {
            if record.phase == .planEnded {
                // Answers only once the business has a plan again. Until then
                // the refusal says where its server is (`take`).
                let connection = try await client.connection(token: token)
                guard record.phase == .planEnded else { return } // The person may have left meanwhile.
                update { $0.phase = .active }
                await take(connection)
                return
            }
            if let change = record.change { try await confirm(change, token: token) }
            if let selection = record.untoldSelection { try await confirm(selection, token: token) }
            guard record.phase == .active else { return }
            if let unanswered = record.outbox { try await post(unanswered, token: token) }
            guard record.phase == .active else { return }
            var next = await compose(asksHealth: asksHealth)
            guard record.phase == .active else { return } // The same.
            next.finished = finished
            // From here to `update` nothing is awaited, so no upload is missed.
            let counts = record.counts
            next.types.removeAll { counts[$0.type] != nil }
            next.types += counts.sorted { $0.key < $1.key }.map { key, count in
                MemberCheckIn.Entry(type: key, records: count.records, bytes: count.bytes, lastSent: record.sent[key])
            }
            next.types.removeAll { !record.connection.selection.contains($0.type) }
            update {
                $0.counts = [:]
                $0.outbox = next
            }
            try await post(next, token: token)
            if finished { await end() } else { await refreshInbox(token: token) }
        } catch { await take(error) }
    }

    private func compose(asksHealth: Bool) async -> MemberCheckIn {
        let facts = await facts()
        var next = MemberCheckIn(
            appVersion: facts.appVersion, iosVersion: facts.iosVersion, backgroundRefresh: facts.backgroundRefresh)
        if asksHealth, let engine, await engine.isHealthDataAccessible() {
            var silent: [String] = []
            let items = record.connection.selection.filter { $0 != MemberInvitation.routes && record.counts[$0] == nil }
            for key in items {
                guard let some = await hasReadings(MemberInvitation.type(of: key), record.connection.historyStart) else { continue }
                next.types.append(MemberCheckIn.Entry(type: key, empty: some ? nil : true))
                if !some, record.sent[key] != nil { silent.append(key) }
            }
            let types = Set(record.selection.typeIdentifiers)
            let readable = await engine.currentReadableHistory(for: types)
            let start = record.connection.historyStart ?? .distantPast
            update {
                $0.silent = silent
                if let readable { $0.readableSince = readable.values.max().flatMap { $0 > start ? $0 : nil } }
            }
        }
        next.readableSince = record.readableSince
        next.serverError = record.serverError
        return next
    }

    private func post(_ checkIn: MemberCheckIn, token: String) async throws {
        let answer = try await client.checkIn(checkIn, token: token)
        update {
            $0.outbox = nil
            $0.lastCheckIn = Date()
        }
        await take(answer)
    }

    /// An answer that arrives after the person left changes nothing: no key is
    /// kept again, and the connection does not come back.
    private func take(_ connection: MemberConnection) async {
        guard record.phase != .left else { return }
        lastAsked = Date()
        if !connection.server.token.isEmpty { try? serverToken.setToken(connection.server.token) }
        let before = record
        update {
            $0.connection = connection
            $0.connection.server.token = ""
            if let selection = $0.untoldSelection { $0.connection.selection = selection }
            // A request that was accepted, even if its own answer got lost.
            for item in $0.inbox?.request?.items ?? [] where connection.agreed.contains(item.key)
                && !$0.invitation.collection.items.contains(where: { $0.key == item.key }) {
                $0.invitation.collection.items.append(item)
                if item.key == HealthTypeCatalog.workoutIdentifier {
                    $0.invitation.collection.workouts = $0.inbox?.request?.workouts ?? []
                }
                $0.hasCaughtUp = false // Its history goes as the first copy did.
            }
        }
        if !record.isSending() || record.readEnd != before.readEnd {
            await stop()
        } else if record.connection.selection != before.connection.selection, let engine {
            await configure(engine.store)
        }
        await start()
    }

    private func take(_ error: any Error) async {
        guard record.phase != .left else { return }
        switch error as? MemberClient.Failure {
        case .planEnded(let connection):
            update {
                $0.phase = .planEnded
                $0.outbox = nil
                $0.counts = [:]
            }
            if let connection { await take(connection) }
        case .refused(status: 410, code: _, message: _):
            await end()
        case .refused(status: 400, code: _, message: _):
            // It would be refused every time, and hold up all that follow.
            update { $0.outbox = nil }
        default:
            break
        }
    }

    private func end() async {
        // Someone who left still has to be able to say so (`finishLeaving`).
        guard record.phase != .left else { return }
        update {
            $0.phase = .ended
            $0.outbox = nil
            $0.counts = [:]
        }
        await stop()
        try? serverToken.setToken(nil)
        try? memberToken.setToken(nil)
    }

    // MARK: - Messages, surveys and requests

    /// Looks for something new while the app is open. There is no push.
    public func lookForNews() async {
        guard receivesInbox else { return }
        await ask(every: 10)
        await noticeEvents()
    }

    private func refreshInbox(token: String) async {
        // Once a day at the least: it lists the coming rounds of a survey, and
        // the list must not run out.
        let isFresh = record.inboxReadAt.map { abs($0.timeIntervalSinceNow) < 86_400 } ?? false
        guard receivesInbox, record.phase == .active,
              record.connection.inboxAt != record.inbox?.inboxAt || (record.inbox != nil && !isFresh) else { return }
        guard record.connection.inboxAt != nil else { return update { $0.inbox = nil } }
        // Without an answer the next check-in asks again.
        guard let inbox = try? await client.inbox(token: token), record.phase == .active else { return }
        update {
            $0.inbox = inbox
            $0.inboxReadAt = Date()
        }
    }

    /// Looks for what a survey waits for. Only here: neither the business nor
    /// PulsHealth is told before the person answers.
    func noticeEvents() async {
        guard receivesInbox, record.isSending() else { return }
        let awaited = record.awaited
        guard !awaited.isEmpty else { return update { $0.events = nil } }
        guard let recent = await recentHealth(awaited), record.isSending() else { return }
        update { $0.notice(recent) }
    }

    public func markMessagesRead() {
        update { $0.readThrough = $0.messages.map(\.sentAt).max() ?? $0.readThrough }
    }

    /// Answers a request for more data. An empty selection turns it down.
    public func answer(_ request: MemberInbox.Request, selection: [String]) async throws {
        guard record.phase == .active, let token = try memberToken.token() else { return }
        let connection: MemberConnection
        do { connection = try await client.answer(request: request.id, selection: selection, token: token) } catch {
            // Withdrawn meanwhile: the next check-in no longer brings it. Any
            // other 410 is about the connection, and the check-in hears that too.
            if case MemberClient.Failure.refused(status: 410, code: _, message: _) = error {
                update { $0.inbox?.request = nil }
            }
            throw error
        }
        guard record.phase == .active else { return }
        // The engine observes the types it started with.
        if !selection.isEmpty { await stop() }
        await take(connection)
        update { $0.inbox?.request = nil }
    }

    /// Sends the answers of a round, now or as soon as the business's server
    /// can be reached. A pause holds back readings, not what the person sends.
    public func send(_ answers: SurveyAnswers) async {
        update {
            var waiting = $0.outgoing ?? []
            waiting.removeAll { $0.answers.survey == answers.survey && $0.answers.round == answers.round }
            $0.outgoing = waiting + [OutgoingAnswers(answers: answers)]
        }
        await deliverAnswers()
    }

    private func deliverAnswers() async {
        guard !isDelivering, record.phase == .active else { return }
        isDelivering = true
        defer { isDelivering = false }
        // Also what the person answers meanwhile.
        var tried: Set<UUID> = []
        while let next = record.outgoing?.first(where: { !tried.contains($0.answers.id) }) {
            let id = next.answers.id
            tried.insert(id)
            if !next.isDelivered {
                let arrived = await deliver(next.answers)
                guard record.phase == .active else { return }
                guard arrived else { continue } // The others may still arrive.
                update { record in
                    if let index = record.outgoing?.firstIndex(where: { $0.answers.id == id }) {
                        record.outgoing?[index].isDelivered = true
                    }
                }
            }
            if next.answers.about == nil {
                guard let token = try? memberToken.token() else { return }
                do { _ = try await client.answered(next.answers, token: token) }
                catch MemberClient.Failure.refused(status: 400..<410, code: _, message: _) {} // Withdrawn meanwhile. It arrived.
                catch { return }
            }
            update {
                $0.outgoing?.removeAll { $0.answers.id == id }
                let round = AnsweredRound(
                    survey: next.answers.survey, title: next.answers.title, round: next.answers.round,
                    answeredAt: next.answers.answeredAt)
                $0.answeredRounds = (($0.answeredRounds ?? []).filter { $0.id != round.id } + [round]).suffix(200)
            }
        }
    }

    /// True once the business's own server confirmed them.
    private func deliver(_ answers: SurveyAnswers) async -> Bool {
        guard let body = try? JSONEncoder.wholeMilliseconds.encode(answers) else { return false }
        for isRetry in [false, true] {
            guard let token = try? serverToken.token(), !token.isEmpty else { return false }
            let server = record.connection.server
            var request = URLRequest(url: server.url.appendingPathComponent("v1/surveys"))
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue(server.user, forHTTPHeaderField: "X-User-ID")
            // The client's session: it follows no redirect.
            guard let (_, response) = try? await client.session.data(for: request),
                  let status = (response as? HTTPURLResponse)?.statusCode else { return false }
            if (200..<300).contains(status) { return true }
            guard status == 401, !isRetry else { return false }
            await checkIn() // The business may have replaced its key.
        }
        return false
    }

    // MARK: - What the person does

    /// Nothing more leaves this iPhone from here on, whether or not PulsHealth
    /// can be told now.
    public func pause() async {
        guard record.isSending() else { return }
        update {
            $0.pausedAt = Date()
            $0.change = $0.phase == .planEnded ? nil : .pause
        }
        await stop()
        await checkIn()
    }

    /// - Parameter skipping: leave out what was recorded during the pause.
    public func resume(skipping: Bool) async throws {
        guard record.isPausedByPerson else { return }
        if record.change == .pause, !isCheckingIn {
            // PulsHealth never heard of the pause.
            update { $0.change = nil }
        } else if record.phase == .active, let token = try memberToken.token() {
            do { try await confirm(.resume, token: token) } catch {
                await take(error)
                throw error
            }
        }
        update {
            if skipping, let start = $0.pausedAt {
                $0.skipped.append(DateInterval(start: start, end: max(start, Date())))
            }
            $0.pausedAt = nil
        }
        await start()
    }

    /// Stops for good. True once PulsHealth knows, and this can be forgotten.
    @discardableResult
    public func leave() async -> Bool {
        // After the business's plan ended too: it may have one again.
        let isKnown = record.phase == .active || record.phase == .planEnded
        update {
            $0.phase = .left
            $0.change = isKnown ? .leave : nil
        }
        try? serverToken.setToken(nil)
        await stop()
        return await finishLeaving()
    }

    /// Tells PulsHealth about a leave it has not heard of.
    @discardableResult
    public func finishLeaving() async -> Bool {
        guard record.phase == .left else { return false }
        if record.change == .leave, let token = try? memberToken.token() {
            do { _ = try await client.change(.leave, token: token) }
            catch MemberClient.Failure.refused, MemberClient.Failure.planEnded {} // It has ended there already.
            catch { return false }
            update { $0.change = nil }
        }
        try? memberToken.setToken(nil)
        return true
    }

    /// Switches an optional item, such as workout routes.
    public func set(_ key: String, shared: Bool) async throws {
        guard record.connection.agreed.contains(key) else { return }
        var selection = record.connection.selection.filter { $0 != key }
        if shared { selection.append(key) }
        guard selection != record.connection.selection else { return }
        if shared, record.phase == .active {
            // On once PulsHealth agrees: until then the check-in can't name it.
            guard let token = try memberToken.token() else { return }
            try await confirm(selection, token: token)
        } else {
            // Off counts at once, like a pause. Without the business's plan
            // nobody else keeps count, so on does too.
            update {
                $0.connection.selection = selection
                $0.untoldSelection = selection
                $0.silent.removeAll { !selection.contains($0) }
            }
            if let engine { await configure(engine.store) }
            await checkIn()
        }
    }

    private func confirm(_ selection: [String], token: String) async throws {
        do {
            let answer = try await client.select(selection, token: token)
            update { $0.untoldSelection = nil }
            await take(answer)
        } catch MemberClient.Failure.refused(status: 400..<410, code: _, message: _) where record.untoldSelection != nil && record.phase != .left {
            // The business is back, and needs an item that was turned off while
            // its plan had ended. Better nothing than that item.
            update {
                $0.untoldSelection = nil
                $0.pausedAt = Date()
                $0.change = .pause
            }
            await stop()
        }
    }

    private func confirm(_ change: MemberClient.Change, token: String) async throws {
        let answer = try await client.change(change, token: token)
        update { if $0.change == change { $0.change = nil } }
        await take(answer)
    }

    // MARK: - Health

    static func healthHasReadings(of identifier: String, since start: Date?) async -> Bool? {
        guard let type = HealthTypeCatalog.descriptor(for: identifier)?.sampleType else { return nil }
        let any = HKSampleQueryDescriptor(
            predicates: [.sample(type: type, predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [], limit: 1)
        return try? await !any.result(for: HKHealthStore()).isEmpty
    }
}

/// The engine's way out. Weak, because the connection owns the engine.
private struct MemberUploads: SyncTransport {
    let send: @Sendable (SyncBatch) async throws -> UploadResult
    init(sync: MemberSync) {
        send = { [weak sync] batch in
            guard let sync else { throw CancellationError() }
            return try await sync.upload(batch)
        }
    }
    func upload(_ batch: SyncBatch) async throws -> UploadResult { try await send(batch) }
}

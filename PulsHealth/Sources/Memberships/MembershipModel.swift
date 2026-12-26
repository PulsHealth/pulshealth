import Foundation
import Observation
import PulsHealthSync
import UIKit

/// The businesses, studies and teams this iPhone shares with, and the
/// invitation on screen. Each connection is a `MemberSync` with a folder and two
/// Keychain items of its own; nothing here touches the app's own sync.
@MainActor @Observable
final class MembershipModel {
    /// An invitation, from the link to joining.
    struct Offer: Identifiable, Equatable {
        enum State: Equatable {
            case loading
            case open(MemberReview)
            case failed(String)
        }
        let id = UUID()
        let host: String
        let code: String
        var state = State.loading
    }

    private(set) var offer: Offer?
    private(set) var isJoining = false
    /// Why the last Continue did not join.
    private(set) var joiningProblem: String?
    /// Oldest first, without those the person left.
    private(set) var connections: [MemberRecord] = []
    /// Those with a sync under way.
    private(set) var syncing: Set<UUID> = []
    /// Synced at least once since the app was opened, whether or not it worked.
    private(set) var tried: Set<UUID> = []
    /// Why the last tap on a connection's page changed nothing.
    var problem: String?
    /// The connection the Connections tab should open.
    var connectionToOpen: UUID?
    /// While the invitation is on screen, its closing animation included.
    var isInvitationOnScreen = false
    /// The same, once nothing covers the tab: a page pushed under a sheet that
    /// is still closing can come up without its title.
    var pageToOpen: UUID? { isInvitationOnScreen ? nil : connectionToOpen }

    typealias RecentHealthReader = @Sendable ([MemberSurvey.When]) async -> RecentHealth?
    typealias Authorize = @MainActor (ExportSelection) async -> Void
    @ObservationIgnored var accessPolicy: @MainActor @Sendable () async -> SyncAccessPolicy = { .free }
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let tokens: @Sendable (String) -> any TokenStore
    @ObservationIgnored private let client: @Sendable (String) -> MemberClient
    @ObservationIgnored private var syncs: [UUID: MemberSync] = [:]
    @ObservationIgnored private var startup: Task<Void, Never>?
    @ObservationIgnored private var isKeepingAwake = false
    @ObservationIgnored private let receivesInbox: Bool
    @ObservationIgnored private let recentHealth: RecentHealthReader?
    /// Runs a first copy with the longer background time iOS 26 gives one
    /// (`BackgroundSyncScheduler.runContinued`). False when there is none now.
    typealias LongRun = @MainActor (HealthSyncEngine, @escaping @Sendable () async -> Void) async -> Bool
    @ObservationIgnored var runLong: LongRun = { _, _ in false }
    /// Runs after any change to a connection, once all of them have been read.
    @ObservationIgnored var onChange: @MainActor () -> Void = {}
    @ObservationIgnored private var hasReadAll = false

    init(
        directory: URL = .applicationSupportDirectory.appending(path: "Memberships", directoryHint: .isDirectory),
        tokens: @escaping @Sendable (String) -> any TokenStore = MembershipModel.makeTokenStore,
        client: @escaping @Sendable (String) -> MemberClient = MembershipModel.makeClient,
        receivesInbox: Bool = false,
        recentHealth: RecentHealthReader? = MembershipModel.makeRecentHealth()
    ) {
        self.directory = directory
        self.tokens = tokens
        self.client = client
        self.receivesInbox = receivesInbox
        self.recentHealth = recentHealth
    }

    /// `scripts/business-demo.sh`, on the Mac that runs the simulator.
    #if DEBUG && targetEnvironment(simulator)
    nonisolated static let demoHost: String? = "localhost:4000"
    #else
    nonisolated static let demoHost: String? = nil
    #endif

    nonisolated static func makeClient(_ host: String) -> MemberClient {
        #if DEBUG && targetEnvironment(simulator)
        if PreviewBusiness.isInUse { return PreviewBusiness.client(host) }
        #endif
        return MemberClient(host: host, scheme: host == demoHost ? "http" : "https")
    }

    /// Nil for what HealthKit has.
    nonisolated static func makeRecentHealth() -> RecentHealthReader? {
        #if DEBUG && targetEnvironment(simulator)
        if PreviewBusiness.isInUse { return PreviewBusiness.recentHealth }
        #endif
        return nil
    }

    nonisolated static func makeTokenStore(_ account: String) -> any TokenStore {
        #if DEBUG && targetEnvironment(simulator)
        if PreviewBusiness.isInUse { return PreviewBusiness.tokens(account) }
        #endif
        return KeychainTokenStore(account: account)
    }

    /// Under which every PulsHealth server is.
    nonisolated static let domain = "pulshealth.com"

    /// Whose invitations this app opens (`MemberLink`).
    nonisolated static func trusts(_ host: String) -> Bool {
        guard host != demoHost else { return true }
        // Read as an address first, so that a port or an odd spelling can't hide the name.
        guard let name = URL(string: "https://\(host)")?.host()?.lowercased() else { return false }
        return name == domain || name.hasSuffix(".\(domain)")
    }

    // MARK: - Launch, and catching up

    /// Finds what is saved and starts observing Health for it. Asked again on
    /// each visit, because nothing can be read before the first unlock.
    func start() async {
        if let startup { return await startup.value }
        let task = Task { await load() }
        startup = task
        await task.value
        startup = nil
    }

    private func load() async {
        let folders = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var isComplete = true
        for folder in folders {
            guard let id = UUID(uuidString: folder.lastPathComponent), syncs[id] == nil else { continue }
            do {
                if let record = try MemberSync.load(from: folder) { add(record) }
            } catch is DecodingError {
                // Damaged, so no later visit reads it. The rest goes on.
            } catch { isComplete = false }
        }
        hasReadAll = isComplete
        changed()
        for sync in syncs.values { await sync.start() }
    }

    /// Sends what is new for every connection.
    func catchUp() async {
        await start()
        for id in syncs.keys { sync(id) }
    }

    func sync(_ id: UUID) {
        guard let sync = syncs[id], !syncing.contains(id) else { return }
        syncing.insert(id)
        keepAwakeForFirstCopy()
        Task {
            if await sync.record.phase == .left {
                if await sync.finishLeaving() { forget(id) }
            } else {
                var hasRun = false
                // Once a launch: iOS shows it on screen, and a copy that some
                // type holds up would come back on every visit.
                if !tried.contains(id), let engine = await sync.engineForFirstCopy() { hasRun = await runLong(engine) { await sync.sync() } }
                if !hasRun {
                    await BackgroundExecution.run("\(AppName.current) sharing") { await sync.sync() }
                }
            }
            syncing.remove(id)
            tried.insert(id)
            keepAwakeForFirstCopy()
        }
    }

    /// Health can't be read while the iPhone is locked, and a first copy can
    /// take longer than it stays awake by itself.
    private func keepAwakeForFirstCopy() {
        let needed = connections.contains { syncing.contains($0.id) && !$0.hasCaughtUp }
        // Only a change: an export or a one-time copy may be keeping it awake.
        guard needed != isKeepingAwake else { return }
        isKeepingAwake = needed
        UIApplication.shared.isIdleTimerDisabled = needed
    }

    /// The same inside a wake that iOS gave its own time limit.
    func catchUpInBackground(_ trigger: WakeTrigger) async {
        await start()
        for sync in syncs.values {
            guard !Task.isCancelled else { return }
            await sync.sync(trigger: trigger)
        }
    }

    /// Whether anything needs the daily wake.
    var isSharing: Bool { connections.contains { !$0.isOver } }

    private func folder(_ id: UUID) -> URL { directory.appending(path: id.uuidString, directoryHint: .isDirectory) }
    private func memberToken(_ id: UUID) -> any TokenStore { tokens("member-\(id.uuidString)") }
    private func serverToken(_ id: UUID) -> any TokenStore { tokens("member-server-\(id.uuidString)") }

    private func add(_ record: MemberRecord) {
        let id = record.id
        syncs[id] = MemberSync(
            record: record, directory: folder(id), memberToken: memberToken(id), serverToken: serverToken(id),
            client: client(record.host), facts: Self.facts(ofShare: receivesInbox),
            accessPolicy: { [weak self] in await self?.accessPolicy() ?? .free },
            receivesInbox: receivesInbox, recentHealth: recentHealth,
            onChange: { [weak self] _ in Task { @MainActor [weak self] in await self?.refresh(id) } })
        show(record)
    }

    /// Reads the record again rather than take the one that was reported:
    /// the reports arrive each in a task of its own, in any order.
    private func refresh(_ id: UUID) async {
        guard let record = await syncs[id]?.record, syncs[id] != nil else { return }
        show(record)
    }

    private func show(_ record: MemberRecord) {
        var next = connections.filter { $0.id != record.id }
        if record.phase != .left { next.append(record) }
        connections = next.sorted { $0.joinedAt < $1.joinedAt }
        changed()
    }

    private func changed() { if hasReadAll { onChange() } }

    private func forget(_ id: UUID) {
        syncs[id] = nil
        connections.removeAll { $0.id == id }
        changed()
        try? memberToken(id).setToken(nil)
        try? serverToken(id).setToken(nil)
        try? FileManager.default.removeItem(at: folder(id))
    }

    private static func facts(ofShare isShare: Bool) -> @Sendable () async -> MemberSync.Facts {
        {
            await MainActor.run {
                MemberSync.Facts(
                    appVersion: appVersion(ofShare: isShare),
                    iosVersion: UIDevice.current.systemVersion,
                    backgroundRefresh: UIApplication.shared.backgroundRefreshStatus == .available)
            }
        }
    }

    /// The server tells the two apps apart by "Share ", so that a help link
    /// opens the one the person joined in.
    static func appVersion(ofShare isShare: Bool) -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        return isShare ? "Share \(version)" : version
    }

    // MARK: - Joining

    /// False when an invitation is already on screen: Continue must accept the
    /// one the person read.
    @discardableResult
    func open(_ link: MemberLink) -> Bool {
        guard offer == nil else { return false }
        switch link {
        case .fix:
            connectionToOpen = (connections.first { $0.needsAttention } ?? connections.first { !$0.isOver })?.id
        case .join(let host, let code):
            if let joined = connections.first(where: { $0.host == host && $0.code == code && !$0.isOver }) {
                connectionToOpen = joined.id
                return true
            }
            offer = Offer(host: host, code: code)
            joiningProblem = nil
            Task { await read() }
        }
        return true
    }

    func close() {
        guard !isJoining else { return }
        offer = nil
    }

    /// Reads the invitation, or reads it again.
    func read() async {
        guard let offer else { return }
        set(.loading, for: offer)
        if let unanswered = unanswered(offer) {
            return set(.open(MemberReview(unanswered.invitation, selection: unanswered.selection)), for: offer)
        }
        do {
            let invitation = try await client(offer.host).invitation(offer.code)
            if let joined = connections.first(where: {
                $0.host == offer.host && $0.invitation.collection.id == invitation.collection.id && !$0.isOver
            }), self.offer?.id == offer.id {
                self.offer = nil
                connectionToOpen = joined.id
                return
            }
            set(.open(MemberReview(invitation)), for: offer)
        } catch { set(.failed(error.localizedDescription), for: offer) }
    }

    private func set(_ state: Offer.State, for offer: Offer) {
        guard self.offer?.id == offer.id else { return }
        self.offer?.state = state
    }

    func edit(_ change: (inout MemberReview) -> Void) {
        guard !isJoining, case .open(var review)? = offer?.state else { return }
        change(&review)
        offer?.state = .open(review)
    }

    /// The last Continue: iOS asks about Health access, PulsHealth and the
    /// business learn who joined, and the first copy is on its way.
    func join(as knownAs: String, email: String? = nil, authorize: Authorize) async -> Bool {
        guard !isJoining, let offer, case .open(let review) = offer.state else { return false }
        isJoining = true
        defer { isJoining = false }
        joiningProblem = nil
        guard review.canContinue(await accessPolicy()) else { return false }
        await authorize(review.setup.exportSelection)
        var application = MemberApplication(host: offer.host, code: offer.code, review: review, knownAs: knownAs, email: email)
        if let id = unanswered(offer)?.id { application.id = id }
        do {
            try application.save(to: unansweredFile)
            let record = try await MemberSync.join(
                application, client: client(offer.host), memberToken: memberToken(application.id),
                serverToken: serverToken(application.id), in: folder(application.id))
            try? FileManager.default.removeItem(at: unansweredFile)
            add(record)
            self.offer = nil
            connectionToOpen = record.id
            await syncs[record.id]?.start()
            sync(record.id)
            return true
        } catch MemberClient.Failure.refused(status: 400..., code: let code, message: let message) {
            // An answer: nobody joined, and the next try is a new one.
            try? FileManager.default.removeItem(at: unansweredFile)
            joiningProblem = message
            if code == "changed" { await read() }
        } catch { joiningProblem = error.localizedDescription }
        return false
    }

    private var unansweredFile: URL { directory.appending(path: "joining.json") }

    /// The last request to join, when its answer never came.
    private func unanswered(_ offer: Offer) -> MemberApplication? {
        MemberApplication.load(from: unansweredFile).flatMap {
            $0.host == offer.host && $0.code == offer.code ? $0 : nil
        }
    }

    // MARK: - What the person does with a connection

    func pause(_ id: UUID) async {
        problem = nil
        await syncs[id]?.pause()
    }

    /// - Parameter skipping: leave out what was recorded during the pause.
    func resume(_ id: UUID, skipping: Bool) async {
        await attempt { try await self.syncs[id]?.resume(skipping: skipping) }
        sync(id)
    }

    func set(_ item: MemberInvitation.Item, on: Bool, in id: UUID) async {
        await attempt { try await self.syncs[id]?.set(item.key, shared: on) }
        if on { sync(id) }
    }

    /// Stops for good and takes it off this iPhone. What was sent stays there.
    func leave(_ id: UUID) async {
        problem = nil
        // Not heard of when offline: it is told on the next visit, and shows
        // here no more either way.
        if await syncs[id]?.leave() ?? true { forget(id) }
    }

    /// Takes one that is over off the list.
    func remove(_ id: UUID) {
        guard connections.contains(where: { $0.id == id && $0.isOver }) else { return }
        forget(id)
    }

    // MARK: - Messages, surveys and requests

    /// Until it is cancelled: what a business sends shows up while the app is open.
    func watchInboxes() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(15))
            guard !Task.isCancelled else { return }
            for sync in syncs.values { await sync.lookForNews() }
        }
    }

    func markMessagesRead(_ id: UUID) async { await syncs[id]?.markMessagesRead() }

    /// - Parameter selection: the items the person says yes to. None is a no.
    func answer(_ request: MemberInbox.Request, selection: [String], in id: UUID) async {
        await attempt { try await self.syncs[id]?.answer(request, selection: selection) }
        if problem == nil, !selection.isEmpty { sync(id) }
    }

    func send(_ answers: SurveyAnswers, in id: UUID) async { await syncs[id]?.send(answers) }

    private func attempt(_ change: () async throws -> Void) async {
        problem = nil
        do { try await change() } catch { problem = error.localizedDescription }
    }
}

extension MemberRecord {
    var needsAttention: Bool { !isOver && (!silent.isEmpty || serverError != nil) }

    /// When their server last confirmed anything.
    var lastSent: Date? { sent.values.max() }

    /// Without the business's plan the person's own limits apply, and a
    /// selection over them pauses in full.
    func isOverPlan(_ policy: SyncAccessPolicy) -> Bool {
        !isCovered && (policy.maximumTypes.map { selection.typeIdentifiers.count > $0 } ?? false)
    }

    /// One of the words `ConnectionRow` has a color for, or one that needs none.
    func status(isSyncing: Bool, policy: SyncAccessPolicy) -> String {
        if isOver { return invitation.isOnce && hasCaughtUp ? "Sent" : "Ended" }
        if isPausedByPerson || isPausedByBusiness { return "Paused" }
        if isWaiting { return "Not approved yet" }
        if isOverPlan(policy) { return "Paused by plan" }
        if serverError != nil { return "Needs attention" }
        if !silent.isEmpty { return "Check Health access" }
        return isSyncing && !hasCaughtUp ? "Syncing" : "Active"
    }

    /// The host of the business's own server, where the readings go.
    var server: String { connection.server.url.host() ?? invitation.collection.server }

    /// Everything was read, and there was nothing: Health access was probably
    /// turned down when iOS asked.
    var foundNothing: Bool { !isOver && lastSent == nil && hasCaughtUp && serverError == nil }

    /// What to turn on in the Health settings. A sync that iOS refused never
    /// catches up, so nothing sent is enough.
    var itemsToCheck: [MemberInvitation.Item] {
        guard silent.isEmpty, !isOver, lastSent == nil, serverError == nil else { return silentItems }
        return invitation.collection.items.filter { connection.selection.contains($0.key) && !$0.isRoutes }
    }

    /// The items Health access is probably off for.
    var silentItems: [MemberInvitation.Item] { invitation.collection.items.filter { silent.contains($0.key) } }
}

extension Date {
    /// "4 min. ago", for the end of a sentence.
    var ago: String {
        timeIntervalSinceNow > -60 ? "just now" : relativeString
    }
}

extension AppModel {
    /// Both apps' way to `MembershipModel.runLong`.
    static func longRun(with scheduler: BackgroundSyncScheduler) -> MembershipModel.LongRun {
        { engine, work in
            guard #available(iOS 26.0, *) else { return false }
            return await scheduler.runContinued(engine: engine, work)
        }
    }
}

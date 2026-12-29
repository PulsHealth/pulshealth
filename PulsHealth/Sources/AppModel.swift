import Foundation
import Observation
import PulsHealthSync

/// The HealthKit work Apply requests: the engine in the app.
/// A seam so the hosted tests can walk onboarding and Apply without iOS's
/// sheets, observer delivery or data queries reaching the test host.
protocol HealthAccessRequesting: Sendable {
    /// `includeRoutes`: whether workouts bring their routes; nil follows the
    /// server's own configuration.
    func authorizationNeeded(for identifiers: [String], includeRoutes: Bool?) async -> Bool
    func requestAuthorization(
        for identifiers: [String], includeRoutes: Bool?
    ) async throws -> HealthAccessRequestOutcome
    func startObserving() async
    func refreshReadableHistory(force: Bool) async -> [String: Date]
    func syncTypes(_ identifiers: [String], reason: SyncReason) async
    func syncAggregate(configID: UUID, reason: SyncReason) async
    func syncActivitySummary(reason: SyncReason) async
}

protocol ServerCapabilitiesReading: Sendable {
    func serverCapabilities() async throws -> ServerCapabilities
}

extension HealthAccessRequesting {
    func authorizationNeeded(for identifiers: [String]) async -> Bool {
        await authorizationNeeded(for: identifiers, includeRoutes: nil)
    }

    func requestAuthorization(for identifiers: [String]) async throws -> HealthAccessRequestOutcome {
        try await requestAuthorization(for: identifiers, includeRoutes: nil)
    }
}

extension HealthSyncEngine: HealthAccessRequesting, ServerCapabilitiesReading {}

/// Where the servers after the first keep their sync state and keys. The hosted
/// tests pass a directory and a token store of their own.
struct ServerStorage {
    /// Holds one folder for each, named by its ID.
    var directory: URL
    var tokenStore: any TokenStore

    init(
        directory: URL = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PulsHealthSync/servers", isDirectory: true),
        tokenStore: any TokenStore = KeychainTokenStore()
    ) {
        self.directory = directory
        self.tokenStore = PerServerTokenStore(tokenStore)
    }

    func folder(_ id: UUID) -> URL { directory.appendingPathComponent(id.uuidString, isDirectory: true) }

    /// Oldest first, which is the order the person added them in.
    func servers() -> [UUID] {
        let keys: Set<URLResourceKey> = [.creationDateKey]
        let folders = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys))) ?? []
        return folders.compactMap { folder -> (id: UUID, added: Date)? in
            guard let id = UUID(uuidString: folder.lastPathComponent) else { return nil }
            return (id, (try? folder.resourceValues(forKeys: keys))?.creationDate ?? .distantPast)
        }
        .sorted { $0.added < $1.added }
        .map(\.id)
    }
}

/// What the app has once, whatever it is connected to: the person's servers
/// (`ServerModel`, one engine each), the plan, iOS's permission sheets, links and
/// the ways out that are not a sync.
///
/// The server screens show one server at a time, `server`. The properties and
/// methods under "The server on screen" at the end of this file are that one's,
/// so a screen reads `model.config` without asking which.
@MainActor
@Observable
final class AppModel {
    /// The first server's engine, which also reads HealthKit for Explore and
    /// Export and keeps the log of what is no server's.
    let engine: HealthSyncEngine
    let scheduler: BackgroundSyncScheduler
    /// Where the durable launch flags live (`onboardingCompleted`,
    /// `authorizationRequested`, …): `.standard` in the app.
    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored private let storage: ServerStorage
    /// Passed on to every server; nil in the app (`ServerModel.healthAccess`).
    @ObservationIgnored private let healthAccess: (any HealthAccessRequesting)?
    @ObservationIgnored private let capabilitiesReader: (any ServerCapabilitiesReading)?
    /// The first is always there, with or without a server in it
    /// (`ServerModel.firstID`). The rest follow in the order they were added.
    private(set) var servers: [ServerModel] = []
    private var selectedServerID = ServerModel.firstID
    @ObservationIgnored private var hasLoadedServers = false
    /// One ID for this iPhone, whichever server asks.
    @ObservationIgnored private var deviceID: String?
    let subscriptions: SubscriptionStore
    /// Changes when a server was added: the Connections tab opens its page.
    var initialSyncReviewRequested = UUID()
    /// Tapped on the Home Screen: the Export tab opens for it (`openSavedExport`).
    var savedExportToOpen: SavedExport.ID?
    var showsPro = false
    var proContext: ProContext = .plan
    let export: ExportModel
    let dataRequests = DataRequestModel()
    let sharing = SharingModel()
    /// Shared on-device review timing, independent of sync and export state.
    let reviews: ReviewRequests
    /// The Explore tab: what HealthKit holds per type, and the analyses
    /// in flight to find out (`ExploreModel`). Read-only over HealthKit.
    let explore: ExploreModel
    /// The type page open in Explore. Here rather than in the view, so the
    /// pause on the way back from it is noticed wherever it was closed.
    /// Debug builds open the page `-PulsInitialType <identifier>` names.
    var exploredType: ExploreRoute? = {
        #if DEBUG
        return UserDefaults.standard.string(forKey: "PulsInitialType").map(ExploreRoute.type)
        #else
        return nil
        #endif
    }() {
        didSet {
            guard exploredType != oldValue else { return }
            reviews.cancelPending()
            // Returning from a complete analysis that found data is a natural
            // pause; opening a page, or leaving an empty or failed one, isn't.
            guard exploredType == nil, case .type(let id) = oldValue,
                  let profile = explore.profiles[id], profile.isComplete, profile.sampleCount > 0 else { return }
            reviews.offer(.explore)
        }
    }

    /// The `start()` task, so callers that need a loaded `config` (the first
    /// foreground `syncNow`) can await it instead of racing the launch.
    @ObservationIgnored private var startTask: Task<Void, Never>?
    /// Durable evidence that a BGProcessing request was submitted/pending versus
    /// the separate fact of whether iOS ever launched it.
    private(set) var backgroundScheduleStatus = BackgroundTaskScheduleStatus()
    var authorizationRequested = false
    /// True while some catalog type's read authorization is still undetermined —
    /// queries against those types fail until the user grants access.
    var needsAuthorization = false
    /// Set when iOS refused to show the permission sheet for some enabled types
    /// (e.g. the iOS 26.5 blood-pressure regression, FB22735935): the request
    /// "succeeds" but the types never appear in the sheet and stay undetermined.
    /// Cleared when a later request actually determines them.
    var authorizationHint: String?
    var lastErrorMessage: String?
    /// True while the first-run flow covers the app (`OnboardingView`). Set
    /// synchronously in `init` so a fresh launch never flashes an unconfigured
    /// dashboard, then corrected in `startBody` once the persisted
    /// configuration has actually been read.
    var showsOnboarding = false
    /// Whether the flow is a replay on an install that already finished it
    /// (Settings → About). Only a replay gets a Close button — a genuine
    /// first run walks forward through the steps instead.
    private(set) var onboardingIsRerun = false
    /// What an incoming `puls://` link is waiting to show: the confirmation for
    /// a valid pairing link, or the reason an unusable one was dropped.
    enum PairingLinkPrompt: Equatable {
        case confirm(PairingPayload)
        case rejected(String)
    }
    /// Set by `handleIncomingURL`, cleared by the prompt's buttons. A link
    /// fills nothing until the user has answered this (`PairingLinkPromptModifier`).
    private(set) var pairingLinkPrompt: PairingLinkPrompt?
    /// A pairing link the user accepted, waiting for Connections → Database to collect
    /// it with `takeConfirmedPairing()` — after the first-run flow, if that is
    /// up (`pairingAwaitsSyncTab`). A hand-off rather than a write into
    /// `config`: the screen keeps the URL and token as local text until Save &
    /// Apply, and a link gets no shortcut past that.
    private(set) var confirmedPairing: PairingPayload?

    /// A setup link — a pairing link that also says which data to send — on
    /// its review screen (`SetupLinkReviewView`), and nowhere else: until
    /// Continue, nothing is applied and the server it names is not contacted.
    private(set) var setupReview: SetupLinkReview?
    /// Continue was tapped, and the server or Apply has not answered yet.
    private(set) var isAcceptingSetup = false
    /// Why the last Continue changed nothing, for the review screen.
    private(set) var setupProblem: String?
    /// A one-time link, from its review to the end of the copy it sends. It
    /// never touches the configuration, the engine or their sync state.
    let oneTime: OneTimeModel
    /// The businesses, studies and teams this iPhone shares with. Like a
    /// one-time link, apart from everything the person syncs for themselves.
    let memberships: MembershipModel
    let reminders: ReminderModel

    /// Types a permission request failed to determine this session. Re-requesting
    /// them just makes the sheet flash and auto-dismiss, so the proactive tab-exit
    /// prompt skips them until something else becomes pending. Session-only on
    /// purpose: after an iOS update fixes the bug, a fresh launch retries once.
    @ObservationIgnored private var undeterminableTypes: Set<String> = []

    /// Types the user answered Don't Allow for on iOS 27's history page ("How
    /// much data would you like to share?"). iOS leaves them undetermined, so
    /// nothing stops the app asking again — but the user just said no, and
    /// declining on the first page is never asked about again. So for the
    /// rest of the session they are treated the same way: not requested
    /// again, and not counted as access still to ask for. A later launch's
    /// Apply may ask again; Settings → Privacy & Security → Health is the
    /// other way back.
    @ObservationIgnored private var declinedTypes: Set<String> = []

    private var started = false

    /// The app passes nothing. The hosted tests pass an engine over a
    /// temporary directory, a scheduler with identifiers iOS will refuse,
    /// a defaults suite of their own and a stand-in for the permission
    /// sheets, so a test model shares no state with the test host's.
    init(
        engine: HealthSyncEngine = HealthSyncEngine(),
        scheduler: BackgroundSyncScheduler? = nil,
        storage: ServerStorage = ServerStorage(),
        defaults: UserDefaults = .standard,
        healthAccess: (any HealthAccessRequesting)? = nil,
        capabilitiesReader: (any ServerCapabilitiesReading)? = nil,
        subscriptions: SubscriptionStore = SubscriptionStore(),
        oneTime: OneTimeModel = OneTimeModel(),
        memberships: MembershipModel = MembershipModel(),
        reminders: ReminderModel? = nil
    ) {
        self.reminders = reminders ?? ReminderModel(center: SystemReminderCenter(), defaults: defaults)
        self.oneTime = oneTime
        self.memberships = memberships
        self.subscriptions = subscriptions
        self.engine = engine
        let others = BackgroundPass()
        self.scheduler = scheduler ?? BackgroundSyncScheduler(engine: engine, alsoCatchUp: { trigger in
            await others.run(trigger)
            await memberships.catchUpInBackground(trigger)
        })
        self.defaults = defaults
        self.storage = storage
        self.reviews = ReviewRequests(defaults: defaults)
        self.export = ExportModel(defaults: defaults)
        self.healthAccess = healthAccess
        self.capabilitiesReader = capabilitiesReader
        self.explore = ExploreModel(engine: engine)
        servers = [ServerModel(
            id: ServerModel.firstID, engine: engine, folder: nil, app: self,
            healthAccess: healthAccess, capabilitiesReader: capabilitiesReader)]
        others.run = { [weak self] trigger in
            for server in self?.servers.dropFirst() ?? [] where !Task.isCancelled {
                await server.catchUpInBackground(trigger)
            }
        }
        sharing.accessPolicy = { [subscriptions] in await subscriptions.currentPolicy() }
        dataRequests.accessPolicy = { [subscriptions] in await subscriptions.currentPolicy() }
        oneTime.accessPolicy = { [subscriptions] in await subscriptions.currentPolicy() }
        memberships.accessPolicy = { [subscriptions] in await subscriptions.currentPolicy() }
        memberships.runLong = Self.longRun(with: self.scheduler)
        memberships.onChange = { [weak self] in Task { await self?.remindAboutMemberships() } }
        AppLanguageSwitch.shared.onChange = { [weak self] in
            Task {
                await self?.remindAboutMemberships()
                await self?.remindAboutServers()
            }
        }
        // An analysis can show the permission sheet too; what it answered
        // for history (iOS 27) is recorded the same way as after Apply's.
        explore.onHealthAccessRequested = { [weak self] in await self?.refreshReadableHistory() }
        // An export's files are health data sitting in the temporary directory
        // until they are shared. The privacy policy says none survives a
        // launch, and this line is what makes that true — for the export the
        // user never got round to sharing, and for whatever a crash or a
        // force-quit left half-written. Here rather than in `start()` because
        // this runs once per process, before any export can, so it can never
        // delete a run's directory out from under it; and it is a synchronous
        // unlink, which works on a locked device too (a background launch).
        HealthExporter.removeAllExports()
        // Shortcuts can still be using what an action gave it.
        ShortcutFiles.removeOld()
        // The Activity screen's diagnostics files (wake records and
        // the event log: no samples, but about health data) go too, with any
        // an earlier build left behind.
        Self.removeDiagnosticsFiles()
        // Reading the persisted configuration is async, and the window is built
        // before it lands. Decide from the two durable flags alone so a first
        // launch opens straight into onboarding: `authorizationRequested` marks
        // any install that has been through Apply, including one that predates
        // this flow. `startBody` re-checks against the loaded configuration.
        showsOnboarding = !defaults.bool(forKey: Self.onboardingCompletedKey)
            && !defaults.bool(forKey: "authorizationRequested")
    }

    var reviewRequestsBlocked: Bool {
        subscriptions.showsGiftWelcome || showsPro || showsOnboarding || dataRequests.pending != nil || dataRequests.isBusy || sharing.invitation != nil || sharing.busy || !sharing.running.isEmpty || isReviewingLink
            || pairingAwaitsSyncTab || lastErrorMessage != nil || needsAuthorization || export.isRunning
            || servers.contains(where: \.blocksReviewRequests)
    }

    // MARK: - Servers

    /// The one the server screens show.
    var server: ServerModel { servers.first { $0.id == selectedServerID } ?? servers[0] }

    /// Every server data can go to, paused ones included.
    var connections: [ServerModel] { servers.filter(\.isConnected) }

    /// Whether the app is sending anywhere, or would as soon as there is data.
    var syncsSomewhere: Bool { servers.contains { $0.configured && !$0.syncPausedByPlan } }

    func select(_ server: ServerModel) { selectedServerID = server.id }

    /// The connection to this server as this user, if there is one.
    func server(matching identity: ServerIdentity?) -> ServerModel? {
        guard let identity else { return nil }
        return connections.first { ServerIdentity(configuration: $0.appliedConfig) == identity }
    }

    private func makeServer(_ id: UUID) -> ServerModel {
        let folder = storage.folder(id)
        return ServerModel(
            id: id,
            engine: HealthSyncEngine(
                store: SyncStateStore(directory: folder, tokenStore: storage.tokenStore, deviceID: deviceID),
                eventLog: SyncEventLog(directory: folder), wakeLog: WakeLog(directory: folder),
                accessPolicy: { [subscriptions] in await subscriptions.currentPolicy(forServer: id) }),
            folder: folder, app: self, healthAccess: healthAccess, capabilitiesReader: capabilitiesReader)
    }

    /// Reads every server's stored state, before any of them can send: Free's
    /// limit is for all of them together.
    private func loadServers() async {
        deviceID = await engine.store.deviceID
        do {
            // Until 2.7 one server was in use and the others were saved.
            try await engine.store.moveInactiveDestinations(into: storage.directory)
        } catch {
            await engine.eventLog.log(.warn, "Saved servers could not be given a place of their own; trying again next launch")
        }
        servers += storage.servers().map(makeServer)
        for server in servers { await server.load() }
        // Left by a server that was never applied, or by a removal cut short.
        for server in servers.dropFirst() where !server.isConnected && !server.stateFileUnreadable {
            drop(server)
        }
        if let shown = connections.first { select(shown) }
        hasLoadedServers = true
    }

    /// Servers the first one's store has just stopped using.
    private func adoptSavedServers() async {
        let known = Set(servers.map(\.id))
        try? await engine.store.moveInactiveDestinations(into: storage.directory)
        for server in storage.servers().filter({ !known.contains($0) }).map(makeServer) {
            await server.load()
            servers.append(server)
            await server.follow()
        }
        await servers[0].refresh()
    }

    /// Where one more server goes: the first place while it is empty, or a new one.
    private func emptyServer() -> ServerModel {
        if isFirstPlaceEmpty { return servers[0] }
        let server = makeServer(UUID())
        servers.append(server)
        Task { await server.follow() }
        return server
    }

    private var isFirstPlaceEmpty: Bool {
        !servers[0].isConnected && !servers[0].isSettingUpInitialSync && !servers[0].stateFileUnreadable
    }

    /// What a server the person adds starts from: who they are. What it gets is
    /// chosen next.
    var newConnection: SyncConfiguration {
        if isFirstPlaceEmpty { return servers[0].config }
        var configuration = SyncConfiguration()
        // From a server of their own, never from one a link set up.
        if let own = connections.map(\.appliedConfig).first(where: { !$0.isSetUpByLink }) {
            configuration.userName = own.userName
            configuration.userEmail = own.userEmail
            configuration.userDateOfBirth = own.userDateOfBirth
            configuration.userBiologicalSex = own.userBiologicalSex
        }
        return configuration
    }

    /// The connection details a person entered, scanned or signed in for. A
    /// server the app has gets them, above all its new key. Any other opens as
    /// one more, for its data to be chosen: nothing of it is stored, and nothing
    /// sent, before Apply. Returns why not, and then nothing changed.
    ///
    /// `edited` is the connection whose details were on screen, nil for a new one.
    func connect(_ setup: DatabaseSetup, editing edited: ServerModel? = nil) async -> String? {
        var setup = setup
        guard let identity = setup.identity(in: edited?.appliedConfig ?? newConnection) else {
            return String(localized: "Enter the server’s address.")
        }
        guard let known = server(matching: identity) else {
            var configuration = newConnection
            configuration.userID = identity.userID
            guard setup.commitNewConnection(to: &configuration) else { return String(localized: "Enter the server’s address.") }
            let server = emptyServer()
            server.config = configuration
            server.isSettingUpInitialSync = true
            select(server)
            initialSyncReviewRequested = UUID()
            return nil
        }
        let draft = known.config
        lastErrorMessage = nil
        _ = setup.commit(to: &known.config)
        guard await known.applyDatabaseConfiguration() else {
            known.config = draft
            return lastErrorMessage ?? String(localized: "Nothing was changed. Try again.")
        }
        select(known)
        initialSyncReviewRequested = UUID()
        // Whoever connects to a server again wants it to sync.
        if edited == nil, known.isPaused { await known.resume() }
        return nil
    }

    /// Reverts a server's edits. One that was never applied goes with them.
    func discardChanges(of server: ServerModel) {
        server.isSettingUpInitialSync = false
        server.config = server.appliedConfig
        guard !server.isConnected, server !== servers[0] else { return }
        drop(server)
        sharing.returnToConnections = UUID()
    }

    func removeConnection(_ server: ServerModel) async -> Bool {
        guard await server.disconnect() else { return false }
        if server !== servers[0] { drop(server) }
        if let shown = connections.first { select(shown) }
        return true
    }

    private func drop(_ server: ServerModel) {
        servers.removeAll { $0 === server }
        Task { await server.close() }
    }

    /// Every server reports here when what is applied to it changes.
    func appliedConfigurationsChanged() {
        Task { await remindAboutServers() }
        subscriptions.serverTypes = servers.reduce(into: [:]) { types, server in
            guard server.isConnected, !server.isPaused else { return }
            types[server.id] = server.appliedConfig.observedTypeIdentifiers
        }
        // A setup link can arrive while another change is being applied. Its
        // review compares the link with what is in use, so it follows.
        if !isAcceptingSetup, let review = setupReview {
            setupReview = review.updated(connections: connections.map(\.appliedConfig))
        }
    }

    // MARK: - Lifecycle

    func start() async {
        if let startTask {
            await startTask.value
            return
        }
        let task = Task { await self.startBody() }
        startTask = task
        await task.value
    }

    private func startBody() async {
        guard !started else { return }
        started = true

        await subscriptions.start()
        await loadServers()
        if !subscriptions.hasPro { export.draft.range = .last30Days }
        authorizationRequested = defaults.bool(forKey: "authorizationRequested")
        // Don't trust the one-shot flag alone: types added to the catalog after
        // the first grant (or an interrupted permission sheet) stay notDetermined
        // and make their syncs fail until access is requested again.
        await refreshNeedsAuthorization()
        // Not awaited: it is one HealthKit round trip, which has been seen to
        // stall for up to its ten-second timeout, and the observer
        // registration at the end of this method must not wait behind it on
        // a background launch. Nothing here needs the answer; the
        // foreground sync asks again before it claims anything.
        Task { await refreshReadableHistory() }
        // Heal installs where the flag was never written because access was
        // already determined when Apply ran (older builds only set it after an
        // actual prompt): a configured setup with nothing left to ask for is
        // exactly the state the observer and BG schedule should run in.
        if servers.contains(where: { !$0.config.observedTypeIdentifiers.isEmpty }), !needsAuthorization {
            markAuthorizationRequested()
        }
        // A server/user change that was applied but never confirmed (the app
        // died between the two) leaves the stored progress pointing at the
        // wrong server. Ask again rather than quietly syncing on.
        if let change = await engine.pendingServerIdentityChange() {
            servers[0].pendingServerChange = change
        }
        // Correct `init`'s guess now the stored configuration is known: an
        // install that already has a server or types (an upgrade from before
        // this flow existed, or one whose Apply predates the durable flag) is
        // configured and must never be sent through first-run onboarding.
        // A state file that exists but could not be read this launch (a
        // prewarm before first unlock: `SyncStateStore.isReadOnly`) hides the
        // configuration it holds behind an empty one. The install is not new,
        // so first-run onboarding stays down — without recording the flag,
        // since this launch cannot see what the file says.
        if showsOnboarding {
            if stateFileUnreadable {
                showsOnboarding = false
            } else if !connections.isEmpty || !servers[0].config.observedTypeIdentifiers.isEmpty
                || authorizationRequested {
                completeOnboarding()
            } else {
                preselectCommonTypesIfUnset()
            }
        }

        for server in servers { await server.follow() }
        await ensureBackgroundCatchupScheduled()
        // The old single-server retry flag belongs only to the server loaded
        // on upgrade. Never carry it to a newly paired account.
        if !stateFileUnreadable, defaults.bool(forKey: Self.profileClearPendingKey) {
            if let id = servers[0].destination?.id {
                defaults.set(true, forKey: Self.profileClearKey(id))
            }
            // An unbound legacy retry cannot safely clear a future account.
            defaults.removeObject(forKey: Self.profileClearPendingKey)
        }

        if authorizationRequested {
            for server in servers { await server.healthAccess.startObserving() }
        }
    }

    // MARK: - Reminders

    /// Every sync that worked puts the reminder about its server off.
    func remindAboutServers() async {
        // Entitlements may not have been read yet; a plan that pauses a sync
        // must be certain before it takes a reminder back.
        var overPlan: Set<UUID> = []
        for server in servers where server.syncPausedByPlan {
            let policy = await subscriptions.currentPolicy(forServer: server.id)
            if !policy.allows(server.appliedConfig) { overPlan.insert(server.id) }
        }
        let connections = connections
        guard hasLoadedServers, !stateFileUnreadable, connections.allSatisfy(\.hasRefreshed) else { return }
        reminders.update(servers: connections.compactMap { server in
            guard !server.isPaused, !overPlan.contains(server.id) else { return nil }
            return ReminderSource.server(
                id: server.id, name: server.name, isPulsHealth: server.usesPulsHealthDatabase,
                policy: reminders.settings.policy,
                types: server.statuses.map { status in
                    ReminderSource.TypeRecord(
                        lastSync: status.state.lastSyncAt,
                        failedAt: status.state.lastError == nil ? nil : status.state.lastErrorAt,
                        isRefused: status.state.terminalFailures != nil)
                })
        })
    }

    private func remindAboutMemberships() async {
        let policy = await subscriptions.currentPolicy()
        reminders.update(memberships: memberships.connections.compactMap {
            ReminderSource.membership($0, isOverPlan: $0.isOverPlan(policy))
        })
    }

    func ensureBackgroundCatchupScheduled() async {
        guard authorizationRequested || memberships.isSharing else { return }
        await scheduler.ensureScheduled()
        refreshBackgroundSchedule()
    }

    /// Read again whenever a server's wake records are.
    func refreshBackgroundSchedule() { backgroundScheduleStatus = scheduler.scheduleStatus() }

    // MARK: - Diagnostics export

    /// Write the wake records (CSV + JSON), the event log (JSON) and the
    /// catch-up schedule (JSON) for the share sheet. Returns the files in a
    /// stable order so the Activity screen can offer them via
    /// `ShareLink`.
    ///
    /// One fixed set of names in a directory of their own
    /// (`diagnosticsDirectory`), each rewritten atomically: the screen
    /// rewrites them on every appearance and as wakes and events change, and that
    /// used to leave four new timestamped files in the temporary directory
    /// each time, forever. An atomic replace also never pulls a file out from
    /// under a share sheet that is reading it. The directory goes when the
    /// screen does (`removeDiagnosticsBundle`) and at every launch.
    func writeDiagnosticsBundle() async -> [URL] {
        let dir = Self.diagnosticsDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let engine = server.engine
        let wakeCSV = await engine.wakeLog.exportCSV()
        let wakeJSON = await engine.wakeLog.exportJSON()
        let eventsJSON = await engine.eventLog.exportJSON()
        let scheduleEncoder = JSONEncoder()
        scheduleEncoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        scheduleEncoder.dateEncodingStrategy = .iso8601
        let scheduleJSON = (try? scheduleEncoder.encode(backgroundScheduleStatus)) ?? Data()
        let files: [(String, Data)] = [
            ("puls-wakes.csv", Data(wakeCSV.utf8)),
            ("puls-wakes.json", wakeJSON),
            ("puls-events.json", eventsJSON),
            ("puls-background-schedule.json", scheduleJSON),
        ]
        var urls: [URL] = []
        for (name, data) in files {
            let url = dir.appendingPathComponent(name)
            if (try? data.write(to: url, options: .atomic)) != nil { urls.append(url) }
        }
        return urls
    }

    /// Deletes the diagnostics files: when the Activity screen
    /// goes, and at launch.
    func removeDiagnosticsBundle() {
        Self.removeDiagnosticsFiles()
    }

    /// Where `writeDiagnosticsBundle` writes, under the temporary directory.
    private nonisolated static var diagnosticsDirectory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("PulsDiagnostics", isDirectory: true)
    }

    /// Removes the diagnostics directory, and the timestamped
    /// `puls-wakes-*`, `puls-events-*` and `puls-background-schedule-*` files
    /// earlier builds left directly in the temporary directory.
    private nonisolated static func removeDiagnosticsFiles() {
        let fm = FileManager.default
        try? fm.removeItem(at: diagnosticsDirectory)
        let legacyPrefixes = ["puls-wakes-", "puls-events-", "puls-background-schedule-"]
        guard let names = try? fm.contentsOfDirectory(atPath: fm.temporaryDirectory.path) else { return }
        for name in names where legacyPrefixes.contains(where: { name.hasPrefix($0) }) {
            try? fm.removeItem(at: fm.temporaryDirectory.appendingPathComponent(name))
        }
    }

    // MARK: - First run

    private static let onboardingCompletedKey = "onboardingCompleted"
    /// An emptied profile whose clearing upload failed (`ProfilePayload.shouldUpload`).
    private static let profileClearPendingKey = "profileClearPending"
    static func profileClearKey(_ id: UUID) -> String {
        "profileClearPending.\(id.uuidString)"
    }

    /// Marks the first run done and leaves the flow. Durable, so the flow is
    /// shown exactly once per install; Settings → About can replay it.
    /// Leaving without an Apply takes the starter set back out of the draft:
    /// someone who joined a business during the first run chose none of it, and
    /// it would wait on the Connections tab as changes of theirs.
    func completeOnboarding() {
        if draftIsPreselected, !isSettingUpInitialSync, appliedConfig.enabledTypes.isEmpty,
           config.enabledTypes == TypePresets.common, config.aggregates.isEmpty {
            config.enabledTypes = []
        }
        draftIsPreselected = false
        defaults.set(true, forKey: Self.onboardingCompletedKey)
        showsOnboarding = false
        onboardingIsRerun = false
    }

    /// The flow's Start Exploring: push the draft (the starter set, and on a
    /// replay whatever else is staged) to the engine, which requests Health
    /// access for anything still undetermined and starts backfilling the newly
    /// enabled types — the same path Save & Apply takes.
    /// The first-run flag is written first so a failure here cannot trap the
    /// user in the flow.
    func finishOnboarding() async {
        // A replay can outlive the screen that opened it. Its broad Apply
        // must never commit a database still waiting for Sync's review.
        if isSettingUpInitialSync {
            completeOnboarding()
            lastErrorMessage = String(localized: "Finish setting up your server on the Connections tab and tap Apply to start its first sync.", comment: "Connections and Apply are a tab and a button of the app")
            return
        }
        draftIsPreselected = false
        defaults.set(true, forKey: Self.onboardingCompletedKey)
        await applyConfiguration(syncNewTypes: true, wholeHistory: true)
        showsOnboarding = false
        onboardingIsRerun = false
    }

    /// Settings → About: replay the flow on a configured install. Nothing
    /// is reset — the existing selection and server stay in the draft.
    func restartOnboarding() {
        guard !isSettingUpInitialSync else { return }
        onboardingIsRerun = true
        preselectCommonTypesIfUnset()
        showsOnboarding = true
    }

    /// Seeds the draft with the Common preset — the starter set the flow's
    /// Health page asks iOS about, and what Explore and Export start from.
    /// Only ever fills an empty draft: a replay must not overwrite what the
    /// user already chose.
    private func preselectCommonTypesIfUnset() {
        guard config.enabledTypes.isEmpty, config.aggregates.isEmpty else { return }
        config.enabledTypes = TypePresets.common
        draftIsPreselected = true
    }

    /// Whether the draft's types are the flow's own choice, not the user's.
    @ObservationIgnored private var draftIsPreselected = false

    /// Requests Health access for the current draft without applying anything
    /// else — the flow's Health page, run before the selection reaches the
    /// engine on its last page.
    func requestOnboardingHealthAccess() async {
        await requestAccessForEnabledTypesIfNeeded(for: server)
    }

    /// Whether the flow's Health page still has a sheet to show: some type in
    /// the draft iOS has never asked about, other than the ones it leaves off
    /// the sheet (`undeterminableTypes`) or the user declined on iOS 27's
    /// history page this session — the same rule `requestAccessForEnabledTypesIfNeeded`
    /// asks by. False lets the page be swiped past; true holds the flow on
    /// it until iOS has been asked.
    ///
    /// Waits for `start()`: before it the draft is empty — a first run's
    /// starter set is preselected there — and an empty draft would read as
    /// nothing to ask.
    func onboardingHealthAccessPending() async -> Bool {
        await start()
        let enabled = server.readIdentifiers.subtracting(declinedTypes).sorted()
        guard !enabled.isEmpty, await server.healthAccess.authorizationNeeded(for: enabled) else { return false }
        let pending = await pendingTypes(among: enabled, for: server)
        return !Set(pending).isSubset(of: undeterminableTypes)
    }

    // MARK: - Export to files

    /// What the Export tab exports: its own draft (`ExportModel.draft`),
    /// initially empty and edited on the tab or from Explore. It is not the
    /// Connections tab's draft: what is chosen there counts only after Apply, and
    /// what is chosen here never reaches the sync at all.
    var exportSelection: ExportSelectionSummary {
        ExportSelectionSummary(selection: export.draft.selection())
    }

    /// A backfill and an export are the same sweep over the same HealthKit
    /// store, each several queries wide. Running both is allowed and neither
    /// corrupts the other (the export's engine shares no state), but each
    /// would crawl — so the screen waits for the backfill rather than start a
    /// multi-minute run that looks hung. Incremental syncs are small and are
    /// not waited for, and neither is a server whose uploads are failing: its
    /// backfill may never finish, and files need no server.
    var exportBlockedByBackfill: Bool { servers.contains(where: \.holdsUpExport) }

    func showPro(_ context: ProContext = .plan) {
        proContext = context
        reviews.cancelPending()
        showsPro = true
    }

    /// Selection stays editable; execution still checks verified entitlements.
    func checkExportRangeAccess() {
        if !subscriptions.hasPro, !SyncAccessPolicy.free.allowsExport(start: export.draft.dates().start) {
            showPro(.exportHistory)
        }
    }

    /// Of what is chosen on the tab, or of a saved export.
    func startExport(_ saved: SavedExport? = nil) {
        let selection = (saved?.draft ?? export.draft).selection()
        guard !exportBlockedByBackfill, !dataRequests.isBusy, !selection.isEmpty else { return }
        Task {
            let policy = await subscriptions.currentPolicy()
            guard policy.allowsExport(start: (saved?.draft ?? export.draft).dates().start) else {
                showPro(.exportHistory)
                return
            }
            guard !exportBlockedByBackfill, !dataRequests.isBusy, !export.isRunning else { return }
            export.start(saved: saved, configuration: appliedConfig, engine: engine) { [weak self] in
                await self?.requestHealthAccessForExport(selection: saved?.draft.selection())
            }
        }
    }

    /// A saved export's name was tapped on the Home Screen. What cannot run now
    /// (an export in flight, history still being sent) leaves the tab to say why.
    func openSavedExport(_ id: SavedExport.ID) {
        if export.showsSaved, let saved = export.saved.first(where: { $0.id == id }) {
            export.closeSaved(thenRun: saved)
            return
        }
        savedExportToOpen = id
        Task {
            await start()
            guard !showsOnboarding, let saved = export.saved.first(where: { $0.id == id }) else { return }
            startExport(saved)
        }
    }

    /// The export's permission step. `HealthExporter` never prompts, and a type
    /// whose access was never requested comes back as a failure, so anything in
    /// the export draft (raw types, aggregates, and workout stream metrics) that iOS still
    /// reports as undetermined is asked for first — one sheet, the same request
    /// Apply makes.
    ///
    /// The draft is built on the tab, so unlike the applied selection it can
    /// hold types no Apply has asked about; this is where they are asked for.
    /// As in Apply, skip types iOS refuses to list in the sheet.
    ///
    /// It does not touch `authorizationRequested`: that flag gates observer
    /// registration and background scheduling, which are the sync's business.
    func requestHealthAccessForExport(selection requested: ExportSelection? = nil) async {
        let selection = requested ?? export.draft.selection()
        guard await healthAccessPending(for: selection) else { return }
        let selected = selection.readAuthorizationIdentifiers.sorted()
        // What was chosen decides about routes, never what the first server
        // syncs: iOS's sheet lists what this screen listed.
        let routes = selection.readsWorkoutRoutes
        let access = servers[0].healthAccess
        let pending = await pendingTypes(among: selected, for: servers[0], includeRoutes: routes)
        do {
            let asking = selected.filter { !declinedTypes.contains($0) }
            switch try await access.requestAuthorization(for: asking, includeRoutes: routes) {
            case .answered:
                undeterminableTypes.formUnion(
                    await pendingTypes(among: selected, for: servers[0], includeRoutes: routes))
            case .declined:
                // The export runs anyway and reports these as unread.
                declinedTypes.formUnion(pending)
            }
        } catch {
            // Not fatal: the export runs and reports what it could not read.
            await engine.eventLog.log(
                .warn, "Health access request before export failed: \(error.logDescription)")
        }
        await refreshNeedsAuthorization()
        // As after Apply's sheet: it may just have limited history (iOS 27)
        // for types the sync also reads, and the engine records it before
        // the next sync reads under it.
        await refreshReadableHistory()
    }

    /// Whether iOS would ask about something in the selection that it can still
    /// ask about.
    func healthAccessPending(for selection: ExportSelection) async -> Bool {
        let selected = selection.readAuthorizationIdentifiers.sorted()
        let routes = selection.readsWorkoutRoutes
        guard !selected.isEmpty,
              await servers[0].healthAccess.authorizationNeeded(for: selected, includeRoutes: routes) else { return false }
        let pending = await pendingTypes(among: selected, for: servers[0], includeRoutes: routes)
        return !Set(pending).isSubset(of: undeterminableTypes.union(declinedTypes))
    }

    // MARK: - Actions

    /// Recomputes the Explore tab's "access incomplete" warning. Scoped to the
    /// types needed for raw sync, aggregates, and enhanced workouts: unrelated
    /// catalog types staying undetermined is normal and must never raise a
    /// warning — only enabled types whose syncs would fail matter.
    private func refreshNeedsAuthorization() async {
        // A type declined on iOS 27's history page is as answered as one
        // declined on the first page, which iOS reports as determined.
        for server in servers where !server.isPaused {
            let enabled = server.readIdentifiers.subtracting(declinedTypes).sorted()
            if !enabled.isEmpty, await server.healthAccess.authorizationNeeded(for: enabled) {
                needsAuthorization = true
                return
            }
        }
        needsAuthorization = false
    }

    /// `ServerModel.refreshReadableHistory` for every server.
    func refreshReadableHistory() async {
        await withTaskGroup(of: Void.self) { group in
            for server in servers { group.addTask { await server.refreshReadableHistory() } }
        }
    }

    /// Types `server` needs that iOS still reports as never-determined, one by one.
    private func pendingEnabledTypes(for server: ServerModel) async -> [String] {
        await pendingTypes(among: server.readIdentifiers.subtracting(declinedTypes).sorted(), for: server)
    }

    private func pendingTypes(
        among identifiers: [String], for server: ServerModel, includeRoutes: Bool? = nil
    ) async -> [String] {
        var pending: [String] = []
        for id in identifiers {
            if await server.healthAccess.authorizationNeeded(for: [id], includeRoutes: includeRoutes) {
                pending.append(id)
            }
        }
        return pending
    }

    /// After a permission request ran, anything still pending is a type iOS
    /// refused to put in the sheet (iOS 26.5 omits blood pressure, FB22735935).
    /// Remember them so we stop re-prompting, and tell the user the manual path.
    private func noteUndeterminableTypes(for server: ServerModel) async {
        let stillPending = await pendingEnabledTypes(for: server)
        undeterminableTypes.formUnion(stillPending)
        guard !stillPending.isEmpty else {
            authorizationHint = nil
            return
        }
        let names = stillPending
            .map { HealthTypeCatalog.localizedName(for: $0) }
            .joinedByCommas
        // Blood pressure is the known case: iOS 26 leaves it off the sheet
        // (FB22735935); iOS 27.0 lists it again. The hint stays for any type
        // a sheet leaves out, so it only names the bug where it applies.
        if #available(iOS 27, *) {
            authorizationHint = String(
                localized: "iOS didn't include some types in the permission sheet: \(names). Enable them manually in Settings → Privacy & Security → Health → PulsHealth.",
                comment: "%@ is a list of health data types. The path is through Apple's Settings app, as it is named there.")
        } else {
            authorizationHint = String(
                localized: "iOS didn't include some types in the permission sheet (a known iOS 26 bug that iOS 27 fixes): \(names). Enable them manually in Settings → Privacy & Security → Health → PulsHealth.",
                comment: "%@ is a list of health data types. The path is through Apple's Settings app, as it is named there.")
        }
    }

    /// The app's single HealthKit permission prompt. Called from Apply/Save when
    /// a configuration is pushed to the engine: any required type whose
    /// read access iOS still reports as undetermined is
    /// requested now, in one sheet, before we start reading. The Explore tab only
    /// *warns* about missing access — it never prompts. Idempotent: once a type
    /// is determined it isn't asked again, so re-applying never re-prompts.
    func requestAccessForEnabledTypesIfNeeded(for server: ServerModel) async {
        let enabled = server.readIdentifiers.sorted()
        if !enabled.isEmpty, await server.healthAccess.authorizationNeeded(for: enabled) {
            // If everything still pending is known-unpromptable (the iOS 26.5
            // blood-pressure regression), asking again just flashes the sheet —
            // keep the hint up and skip to the per-object step.
            let pending = await pendingEnabledTypes(for: server)
            if !Set(pending).isSubset(of: undeterminableTypes) {
                do {
                    let asking = enabled.filter { !declinedTypes.contains($0) }
                    switch try await server.healthAccess.requestAuthorization(for: asking) {
                    case .answered:
                        markAuthorizationRequested()
                        await noteUndeterminableTypes(for: server)
                    case .declined:
                        // Don't Allow on iOS 27's history page: the user's
                        // answer, not a failure — no banner, and asked, so
                        // the observer and background schedule run as they
                        // do after a Don't Allow on the first page.
                        markAuthorizationRequested()
                        declinedTypes.formUnion(pending)
                    }
                } catch {
                    lastErrorMessage = error.localizedDescription
                }
            }
        } else {
            authorizationHint = nil
            // Access for every enabled type is already determined (a reinstall
            // keeps HealthKit grants but not UserDefaults; or the user granted
            // access from Settings → Health before the first Apply). Without
            // the flag, every later launch skipped the observer registration
            // and the BGProcessing schedule, and the Explore tab kept showing the
            // welcome banner — background sync silently stopped after a
            // reinstall until the user tapped Apply again in each session.
            if !enabled.isEmpty { markAuthorizationRequested() }
        }
        await refreshNeedsAuthorization()
    }

    /// Durable "we have asked, or never need to ask, for Health access" — the
    /// gate for observer registration and background catch-up scheduling.
    private func markAuthorizationRequested() {
        guard !authorizationRequested else { return }
        authorizationRequested = true
        defaults.set(true, forKey: "authorizationRequested")
    }

    /// The PulsHealth account was just edited. Every connection that sends as it
    /// gets the same details, so the next sync does not put the old ones back.
    func updateAppliedAccountProfile(_ profile: AccountProfile) async -> Bool {
        var updated = true
        for server in connections where server.usesPulsHealthDatabase && server.appliedConfig.userID == profile.userID {
            updated = await server.updateAppliedProfile(profile) && updated
        }
        return updated
    }

    // MARK: - Server / user change

    var pendingServerChange: ServerIdentityChange? { servers.compactMap(\.pendingServerChange).first }

    /// The edit names a server the app does not sync to yet, so it becomes one
    /// more connection, and the one that was being edited stays as it was.
    func confirmServerChange() {
        guard let edited = servers.first(where: { $0.pendingServerChange != nil }) else { return }
        edited.pendingServerChange = nil
        Task {
            var configuration = edited.config
            // From launch: the change was already applied, by an app that knew
            // one server at a time. What it replaced comes back as its own.
            if ServerIdentity(configuration: configuration) == ServerIdentity(configuration: edited.appliedConfig) {
                await edited.applyConfiguration(syncNewTypes: true, serverChangeConfirmed: true, wholeHistory: true)
                await adoptSavedServers()
                return
            }
            edited.config = edited.appliedConfig
            configuration.isPaused = false
            guard await add(configuration) == nil else { return }
            initialSyncReviewRequested = UUID()
        }
    }

    /// Dismiss the prompt without applying. The draft keeps what was typed so
    /// the user can adjust it; nothing has reached the engine.
    func cancelServerChange() {
        for server in servers { server.pendingServerChange = nil }
    }

    /// Applies one more connection and starts sending to it. Returns why it could
    /// not, and then nothing of it stays.
    private func add(_ configuration: SyncConfiguration, to place: ServerModel? = nil) async -> String? {
        let server = place ?? emptyServer()
        let draft = server.config
        server.config = configuration
        lastErrorMessage = nil
        guard await server.applyConfiguration(syncNewTypes: true, wholeHistory: true) else {
            server.pendingServerChange = nil
            server.config = draft
            if server !== servers[0] { drop(server) }
            return lastErrorMessage ?? String(localized: "Nothing was changed. Try again.")
        }
        select(server)
        return nil
    }

    // MARK: - Pairing links

    /// Keep the reviewed request stable until it is dismissed, regardless of delivery method.
    func openRequestLink(_ text: String) throws {
        guard dataRequests.pending == nil, !dataRequests.isBusy, sharing.invitation == nil else {
            throw CollectionError(String(localized: "Finish or close the current request before opening another.", comment: "A request is someone asking for a copy of health data"))
        }
        switch try RequestInvitation(text) {
        case .file:
            dataRequests.open(text.trimmingCharacters(in: .whitespacesAndNewlines))
        case .collection(let invitation):
            sharing.invitation = invitation
        }
    }

    /// A link, of any kind but a request, waits for an answer. First one wins:
    /// what is on screen must be what Continue accepts.
    private var isReviewingLink: Bool {
        pairingLinkPrompt != nil || setupReview != nil || oneTime.review != nil || memberships.offer != nil
    }

    /// Opens the review of a one-time link. False when another link is on screen.
    @discardableResult
    private func offerOneTime(_ link: OneTimeLink) -> Bool {
        guard !isReviewingLink, oneTime.open(link) else { return false }
        let label = oneTime.review?.request.serverLabel ?? ""
        // Never the link: it carries the token. Host only.
        Task { await engine.eventLog.log(.info, "One-time link for \(label) opened — waiting for review") }
        return true
    }

    /// A code scanned or pasted on a screen that is not for that kind of code.
    /// It leads where the same link leads when it is tapped.
    func open(_ code: IncomingCode) throws {
        switch code {
        case .request(let link): try openRequestLink(link)
        case .pairing(let payload): offerPairing(payload)
        case .once(let link):
            guard offerOneTime(link) else {
                throw CollectionError(String(localized: "Finish or close the link that is open before opening another."))
            }
        case .member(let link):
            guard !isReviewingLink else {
                throw CollectionError(String(localized: "Finish or close the link that is open before opening another."))
            }
            openMember(link)
        }
    }

    private func openMember(_ link: MemberLink) {
        memberships.open(link)
        // The link from a business that misses something, on an iPhone that no
        // longer shares with it.
        if link == .fix, memberships.connectionToOpen == nil { sharing.returnToConnections = UUID() }
    }

    /// The last Continue of an invitation (`MembershipModel.join`).
    func joinBusiness(as knownAs: String, email: String?) async {
        let joined = await memberships.join(as: knownAs, email: email) { [weak self] selection in
            #if DEBUG && targetEnvironment(simulator)
            // iOS's own sheet would end a UI test's way through the screens.
            if PreviewBusiness.isInUse { return }
            #endif
            await self?.requestHealthAccessForExport(selection: selection)
        }
        guard joined else { return }
        // As with a setup link: iOS has just asked about what it names, which
        // is what the first run's last page is for.
        if showsOnboarding { completeOnboarding() }
        await ensureBackgroundCatchupScheduled()
    }

    /// Raises what a pairing code has to get through: the review of a setup
    /// link, or the "Pair with …?" prompt. First one wins (`handleIncomingURL`).
    private func offerPairing(_ payload: PairingPayload) {
        guard payload.selection == nil else { return offerSetup(payload) }
        guard !isReviewingLink else { return }
        pairingLinkPrompt = .confirm(payload)
        let label = pairingConfirmation(for: payload).serverLabel
        Task {
            await engine.eventLog.log(.info, "Pairing link for \(label) opened — waiting for confirmation")
        }
    }

    /// The web addresses iOS opens here instead of in the browser, beside a data
    /// request's (`RequestInvitation.isRequest`). They are also what the
    /// associated domains in `project.yml` name.
    private static func isWebLink(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host()?.lowercased() else { return false }
        let page = url.pathComponents.dropFirst().first
        return host == "pulshealth.com" && ["setup", "once"].contains(page)
            || host == PulsHealthDatabase.viewerURL.host() && page == "join"
    }

    /// Entry point for `onOpenURL`: a tapped `puls://pair?…` link, or the same
    /// string read from the server's QR code by the iOS Camera app. A link that
    /// also says which data to send opens its own review (`offerSetup`), and so
    /// do a one-time link, `puls://once?…` (`OneTimeModel`), and a business's
    /// invitation, `puls://join?…` (`MembershipModel`). The web address of each
    /// arrives here too (`isWebLink`).
    ///
    /// **A link is untrusted input.** Any web page or app can fire one, so this
    /// never touches the configuration, the draft or the fields. It parses the
    /// link — `PairingPayload.parse` re-validates the URL and the UUID exactly
    /// as it does for a scanned code — and raises a prompt naming the host. The
    /// values go nowhere until the user accepts, and then only as far as a scan
    /// would take them: into the server fields, tested, not applied.
    func handleIncomingURL(_ url: URL) {
        if RequestInvitation.isRequest(url) {
            do { try openRequestLink(url.absoluteString) }
            catch { dataRequests.error = error.localizedDescription }
            return
        }
        guard url.scheme?.lowercased() == PairingPayload.scheme || Self.isWebLink(url) else { return }
        Task {
            // A link can be what launches the app. Both things the prompt
            // depends on are only known once `start()` has read the stored
            // state: whether a server is already configured (the "replaces"
            // warning), and whether the first-run flow is really up — `init`
            // guesses that from two flags and `startBody` corrects it.
            await start()
            // First one wins. The prompt on screen must describe the payload
            // that accepting it delivers; a second link swapping the payload
            // underneath an alert that still names the first host would defeat
            // the whole confirmation.
            guard !isReviewingLink else {
                await engine.eventLog.log(.warn, "Pairing link ignored — another one is awaiting an answer")
                return
            }
            do {
                if let link = try MemberLink.parse(url.absoluteString, trusts: MembershipModel.trusts) {
                    await memberships.start()
                    if !isReviewingLink { openMember(link) }
                    return
                }
            } catch {
                pairingLinkPrompt = .rejected(error.localizedDescription)
                return
            }
            if OneTimeLink.recognizes(url.absoluteString) {
                switch OneTimeLink.parse(url.absoluteString) {
                case .success(let link):
                    offerOneTime(link)
                case .failure(let failure):
                    pairingLinkPrompt = .rejected(failure.localizedDescription)
                }
                return
            }
            // Never log the link itself: it carries the token. Host only.
            switch PairingPayload.parse(url.absoluteString) {
            case .success(let payload):
                offerPairing(payload)
            case .failure(let failure):
                pairingLinkPrompt = .rejected(PairingConfirmation.rejectionMessage(for: failure))
                await engine.eventLog.log(
                    .warn, "Pairing link not used: \(failure.logDescription)")
            }
        }
    }

    /// What the prompt says about `payload`, worked out when the prompt is
    /// shown rather than when the link arrived: a link that lands during the
    /// flow's final Apply is only presented once the cover is down, and by
    /// then both halves of the answer have changed — a server is applied, and
    /// accepting leads to Connections → Database, not into the flow.
    func pairingConfirmation(for payload: PairingPayload) -> PairingConfirmation {
        PairingConfirmation(
            payload: payload,
            connected: connections.compactMap { ServerIdentity(configuration: $0.appliedConfig) },
            // Always Connections → Database: the first-run flow has no database step
            // any more, so a link accepted during it waits for the flow to end and
            // lands there (`pairingAwaitsSyncTab`).
            destination: .settings)
    }

    /// The prompt's Continue. Takes the payload the prompt *displayed* and
    /// refuses anything else, for the same reason as first-one-wins above.
    ///
    /// Synchronous, like `confirmServerChange`: an alert button's action and
    /// the dismissal of its binding land in the same turn.
    func confirmPairingLink(_ payload: PairingPayload) {
        guard case .confirm(let pending) = pairingLinkPrompt, pending == payload else { return }
        pairingLinkPrompt = nil
        confirmedPairing = payload
        let label = pairingConfirmation(for: payload).serverLabel
        Task {
            await engine.eventLog.log(
                .info, "Pairing link for \(label) accepted — server details filled in, nothing applied")
        }
    }

    /// Cancel on the confirmation, or OK on the "can't be used" notice.
    func dismissPairingLink() {
        guard let prompt = pairingLinkPrompt else { return }
        pairingLinkPrompt = nil
        if case .confirm(let payload) = prompt {
            let label = pairingConfirmation(for: payload).serverLabel
            Task { await engine.eventLog.log(.info, "Pairing link for \(label) declined") }
        }
    }

    // MARK: - Setup links

    /// Opens the review of a setup link, whichever way it arrived: opened,
    /// scanned or pasted. First one wins, as with a pairing link. The review on
    /// screen must be of the link that Continue accepts.
    func offerSetup(_ payload: PairingPayload) {
        guard !isReviewingLink,
              var review = SetupLinkReview(payload: payload, connections: connections.map(\.appliedConfig)) else { return }
        review.fit(to: setupPolicy(for: payload))
        setupProblem = nil
        setupReview = review
        // Never the link: it carries the token. Host only.
        let label = review.serverLabel
        Task {
            await engine.eventLog.log(
                .info, "Setup link for \(label) opened — waiting for review")
        }
    }

    /// A switch on the review screen. Ignored once Continue is running, so what
    /// is applied is what was on screen when it was tapped.
    func editSetup(_ change: (inout SetupLinkReview) -> Void) {
        guard !isAcceptingSetup, var review = setupReview else { return }
        change(&review)
        setupReview = review
    }

    /// Cancel. Nothing was applied, so there is nothing to undo.
    func dismissSetup() {
        guard !isAcceptingSetup, let review = setupReview else { return }
        setupReview = nil
        setupProblem = nil
        Task { await engine.eventLog.log(.info, "Setup link for \(review.serverLabel) declined") }
    }

    /// What the plan leaves for the server a setup link names.
    func setupPolicy(for payload: PairingPayload) -> SyncAccessPolicy {
        subscriptions.policy(
            forServer: server(matching: ServerIdentity(url: payload.serverURL, userID: payload.userID))?.id)
    }

    /// The review's Continue: checks that the server takes the link, applies
    /// it, asks iOS for Health access and starts the first sync.
    ///
    /// The connection test comes first because it can fail without a trace,
    /// and only now because it hands the server a token and this iPhone's
    /// identifier, which the person had not agreed to before. A failure of
    /// any kind leaves the configuration, and any edit in progress, as it was.
    func acceptSetup(session: URLSession? = nil) async {
        guard !isAcceptingSetup, let review = setupReview else { return }
        guard !stateFileUnreadable else {
            setupProblem = StateUnreadableNotice.message
            return
        }
        isAcceptingSetup = true
        defer { isAcceptingSetup = false }
        setupProblem = nil
        // The server it names if the app has it, else one more.
        let existing = server(matching: ServerIdentity(url: review.payload.serverURL, userID: review.payload.userID))
        let target = existing ?? emptyServer()
        func fail(_ problem: String?) {
            setupProblem = problem
            if existing == nil, target !== servers[0] { drop(target) }
        }
        guard review.canContinue(await subscriptions.currentPolicy(forServer: target.id)) else { return fail(nil) }

        let result = await target.testConnection(
            url: review.payload.serverURL, token: review.payload.token, userID: review.payload.userID, session: session)
        if let problem = SetupLinkReview.problem(for: result) {
            await engine.eventLog.log(.warn, "Setup link for \(review.serverLabel) not applied: \(result.logMessage)")
            return fail(problem)
        }

        let shown = lastErrorMessage
        lastErrorMessage = nil
        if let existing {
            let draft = existing.config
            var configuration = existing.appliedConfig
            review.commit(to: &configuration)
            existing.config = configuration
            guard await existing.applyConfiguration(syncNewTypes: true) else {
                existing.config = draft
                setupProblem = lastErrorMessage ?? String(localized: "Nothing was changed. Try again.")
                lastErrorMessage = shown
                return
            }
            select(existing)
            if existing.isPaused { await existing.resume() }
        } else {
            var configuration = SyncConfiguration()
            review.commit(to: &configuration)
            if let problem = await add(configuration, to: target) {
                setupProblem = problem
                lastErrorMessage = shown
                return
            }
        }
        setupReview = nil
        // During first run the link is the setup: iOS has just asked about
        // exactly the types it named, which is what the flow's last page is for.
        if showsOnboarding { completeOnboarding() }
        initialSyncReviewRequested = UUID()
    }

    // MARK: - The PulsHealth database

    /// Logs a pairing code the PulsHealth sign-in sheet handed back. Like a
    /// confirmed link it only fills Connections → Database's fields; Save & Apply
    /// applies it. The host only, never the code: it carries the token.
    func noteSignInPairing(_ payload: PairingPayload) {
        let label = pairingConfirmation(for: payload).serverLabel
        Task {
            await engine.eventLog.log(
                .info, "Signed in to the PulsHealth server (\(label)) — details filled in, nothing applied")
        }
    }

    /// True while an accepted link is waiting for Connections → Database, i.e. the
    /// first-run flow is not the one that should take it. RootView switches to
    /// the Connections tab and pushes the Database screen on this.
    var pairingAwaitsSyncTab: Bool { confirmedPairing != nil && !showsOnboarding }

    /// One-shot: the screen that fills its fields from the payload takes it.
    func takeConfirmedPairing() -> PairingPayload? {
        defer { confirmedPairing = nil }
        return confirmedPairing
    }

    /// Validates a user ID edit: a UUID in any case or nil. Normalized to
    /// lowercase to match `PulsDefaultUser.id`; the server treats the ID
    /// case-insensitively but the stored identity compares lowercased.
    nonisolated static func normalizedUserID(_ text: String) -> String? {
        UUID(uuidString: text.trimmingCharacters(in: .whitespacesAndNewlines))
            .map { $0.uuidString.lowercased() }
    }

    // MARK: - Syncing

    func syncNow(trigger: String) async {
        // A cold launch's `.active` transition can land before `start()` has
        // loaded the persisted config, in which case the servers would look
        // empty and skip the launch sync.
        await start()
        guard trigger == "foreground" else { return await server.syncNow(trigger: trigger) }
        await subscriptions.beginForegroundVisit()
        // Off the sync's critical path: capabilities only gate UI.
        for server in servers { Task { await server.refreshServerCapabilities() } }
        await withTaskGroup(of: Void.self) { group in
            for server in servers { group.addTask { await server.syncNow(trigger: trigger) } }
        }
    }

    /// Before iOS may suspend the app.
    func persistNow() async {
        for server in servers { await server.engine.store.persistNow() }
    }

    // MARK: - Aggregates

    // Edits to the Sync draft's aggregates go through `editAggregates(.sync)`
    // (Aggregates/AggregateScope.swift), shared with the export's.

    func syncAggregate(id: UUID) {
        Task { await server.engine.syncAggregate(configID: id, reason: .manual) }
    }

    /// Remove every stored type profile. These are summaries, never samples.
    func deleteAnalysis() async {
        await explore.deleteAll()
        await engine.eventLog.log(.info, "Stored type analyses deleted")
    }

}

/// What the app does in the background besides the first server's sync. Set once
/// the model exists, because the scheduler is made before it.
@MainActor
private final class BackgroundPass {
    var run: @MainActor (WakeTrigger) async -> Void = { _ in }
}

// MARK: - The server on screen

extension AppModel {
    var config: SyncConfiguration {
        get { server.config }
        set { server.config = newValue }
    }
    var appliedConfig: SyncConfiguration { server.appliedConfig }
    var isSettingUpInitialSync: Bool {
        get { server.isSettingUpInitialSync }
        set { server.isSettingUpInitialSync = newValue }
    }
    var isUpdatingConnection: Bool { server.isUpdatingConnection }
    var activeConnectionTests: Int { server.activeConnectionTests }
    var statuses: [TypeSyncStatus] { server.statuses }
    var aggregateStates: [UUID: AggregateSyncState] { server.aggregateStates }
    var events: [SyncEvent] { server.events }
    var wakeRecords: [WakeRecord] { server.wakeRecords }
    var readableHistory: [String: Date] { server.readableHistory }
    var serverStats: [String: TypeServerStats] { server.serverStats }
    var serverStatsError: String? { server.serverStatsError }
    var reconciling: Set<String> { server.reconciling }
    var lastConnectionTest: ConnectionTestRecord? { server.lastConnectionTest }

    var configured: Bool { server.configured }
    var usesPulsHealthDatabase: Bool { server.usesPulsHealthDatabase }
    var isSyncingAll: Bool { server.isSyncingAll }
    var continuedBackfillPending: Bool { server.continuedBackfillPending }
    var backfillActive: Bool { server.backfillActive }
    var anySyncActive: Bool { server.anySyncActive }
    var typesBackfilling: Int { server.typesBackfilling }
    var typesFailed: Int { server.typesFailed }
    var totalSamples: Int { server.totalSamples }
    var totalBytes: Int { server.totalBytes }
    var backfillRemaining: TimeInterval? { server.backfillRemaining }
    var hasPendingChanges: Bool { server.hasPendingChanges }
    var hasPendingSettingsChanges: Bool { server.hasPendingSettingsChanges }
    var pendingChangesSummary: String { server.pendingChangesSummary }
    var serverSupportsReconciliation: Bool { server.serverSupportsReconciliation }
    var serverSupportsStats: Bool { server.serverSupportsStats }

    var syncProContext: ProContext { server.syncProContext }
    var syncPausedByPlan: Bool { server.syncPausedByPlan }
    var syncPlanNotice: String? { server.syncPlanNotice }
    func acceptSyncTypeSelection(_ proposed: SyncConfiguration) -> Bool { server.acceptSyncTypeSelection(proposed) }
    func setSyncRawTypes(_ types: Set<String>) { server.setSyncRawTypes(types) }
    func syncTypeRequiresPro(_ identifier: String) -> Bool { server.syncTypeRequiresPro(identifier) }
    func setSyncStartDate(_ date: Date) { server.setSyncStartDate(date) }

    @discardableResult
    func applyConfiguration(syncNewTypes: Bool = false, wholeHistory: Bool = false) async -> Bool {
        await server.applyConfiguration(syncNewTypes: syncNewTypes, wholeHistory: wholeHistory)
    }
    @discardableResult
    func applyDatabaseConfiguration() async -> Bool { await server.applyDatabaseConfiguration() }
    func applyChanges() async { await server.applyChanges() }
    func refresh() async { await server.refresh() }
    func discardChanges() { discardChanges(of: server) }
    func startBackfill() async { await server.startBackfill() }
    func syncOne(_ identifier: String) async { await server.syncOne(identifier) }
    func refreshServerStats() async { await server.refreshServerStats() }
    func refreshServerCapabilities() async { await server.refreshServerCapabilities() }
    func reconcile(_ identifier: String) async { await server.reconcile(identifier) }
    func clearEvents() async { await server.clearEvents() }
    func resetType(_ identifier: String) async { await server.resetType(identifier) }
    func resetAll() async { await server.resetAll() }
    func resetAggregate(id: UUID) async { await server.resetAggregate(id: id) }
    func testConnection(url: URL, token: String, userID: String? = nil, session: URLSession? = nil) async -> ConnectionTestResult {
        await server.testConnection(url: url, token: token, userID: userID, session: session)
    }

    // MARK: - All of them

    /// Every type some server is sent.
    var syncedTypes: Set<String> { servers.reduce(into: []) { $0.formUnion($1.appliedConfig.enabledTypes) } }

    /// How a type is doing, on the first server that is sent it.
    func syncStatus(for identifier: String) -> TypeSyncStatus? {
        servers.lazy.filter { !$0.isPaused }.compactMap { $0.statuses.first { $0.id == identifier } }.first
    }

    func requestAccessForEnabledTypesIfNeeded() async {
        for server in servers where !server.isPaused { await requestAccessForEnabledTypesIfNeeded(for: server) }
    }

    /// Whether this launch could not read what is stored (`ServerModel.stateFileUnreadable`).
    var stateFileUnreadable: Bool { servers.contains(where: \.stateFileUnreadable) }

    /// `ServerModel.readsLookBlocked` for every server that has something to read.
    var readsLookBlocked: Bool {
        let reading = servers.filter { !$0.statuses.isEmpty && !$0.isPaused }
        return !reading.isEmpty && reading.allSatisfy(\.readsLookBlocked)
    }
}

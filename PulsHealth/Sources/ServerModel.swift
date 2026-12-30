import Foundation
import Observation
import PulsHealthSync

/// One server the person syncs to: the engine that sends to it, the edits
/// waiting for Apply, and how it is going. Any number of them run at once, each
/// with its own types, progress and key, and none knows about another.
///
/// `AppModel` keeps the list and what the app has once: the plan, iOS's
/// permission sheets, links, export. The two live as long as each other.
@MainActor
@Observable
final class ServerModel: Identifiable {
    /// The first server's ID. Its state stays where the app's only server
    /// always kept it, so an update moves nothing; it is there from the start,
    /// with or without a server in it. Every other has a folder named by its ID.
    nonisolated static let firstID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))

    let id: UUID
    let engine: HealthSyncEngine
    /// Holds everything about this server. Nil for the first.
    @ObservationIgnored let folder: URL?
    @ObservationIgnored private let app: AppModel
    /// HealthKit's permission state and sheets: the engine in the app.
    @ObservationIgnored let healthAccess: any HealthAccessRequesting
    @ObservationIgnored private let capabilitiesReader: any ServerCapabilitiesReading
    @ObservationIgnored private var followers: [Task<Void, Never>] = []

    private(set) var statuses: [TypeSyncStatus] = []
    /// Whether `statuses` has been read yet.
    @ObservationIgnored private(set) var hasRefreshed = false
    /// Per-aggregate-config sync progress, keyed by config ID.
    private(set) var aggregateStates: [UUID: AggregateSyncState] = [:]
    /// Values of the aggregates sent so far, each once. Worked out when the
    /// states change, not at every redraw.
    private(set) var aggregateValuesSent = 0
    private(set) var events: [SyncEvent] = []
    /// Durable per-wake telemetry for the Background Activity screen. Refreshed
    /// from the engine's WakeLog whenever a wake finishes (engine `changes()`).
    private(set) var wakeRecords: [WakeRecord] = []
    private(set) var isSyncingAll = false
    /// True from the moment the iOS 26 continued-processing backfill is
    /// submitted until it shows up: its first type starts backfilling, or its
    /// wake ends (completed, expired, skipped while locked), or it never ran at
    /// all (`continuedBackfillLaunchTimeout`). The task runs outside this model,
    /// and until its sweep claims anything nothing else said a backfill was
    /// coming — so Sync Now or a second Send History Now could run
    /// alongside it. Part of `backfillActive`, which gates both.
    private(set) var continuedBackfillPending = false
    /// When the pending continued backfill was submitted: its wake record
    /// starts after this.
    @ObservationIgnored private var continuedBackfillSubmittedAt: Date?
    /// Server-side aggregates from GET /v1/stats, keyed by type identifier.
    private(set) var serverStats: [String: TypeServerStats] = [:]
    private(set) var serverStatsError: String?
    private(set) var reconciling: Set<String> = []
    /// What the server advertised on its last successful
    /// `GET /v1/capabilities` — in memory only, refreshed after applying a
    /// configuration and on every foreground while a server is configured.
    /// Nil means unknown (never fetched, or the server has no such endpoint),
    /// and unknown hides the feature-gated UI: reconciliation needs `digest`
    /// + `uuids`, the per-type server rows need `stats`.
    private(set) var serverCapabilities: ServerCapabilities?
    /// Tests and previews answer in place of the network.
    @ObservationIgnored var invitationSession = URLSession.shared
    /// The last Test Connection this session and the URL it ran against, so
    /// the server's page can say what is known about it without testing again.
    /// Not persisted: a fresh launch knows nothing.
    private(set) var lastConnectionTest: ConnectionTestRecord?
    /// The live editing draft bound by the Raw Samples and Aggregates pickers,
    /// the server's own screens and Settings.
    var config = SyncConfiguration()
    /// Snapshot of what's actually been pushed to the engine. The pickers edit
    /// `config` freely; changes only reach the engine (and start backfilling)
    /// when `applyChanges()` advances this to match.
    private(set) var appliedConfig = SyncConfiguration() {
        didSet {
            if appliedConfig.aggregates != oldValue.aggregates || appliedConfig.startDate != oldValue.startDate {
                countAggregateValues()
            }
            app.appliedConfigurationsChanged()
        }
    }
    /// The saved connection, once a server has been applied.
    private(set) var destination: SavedSyncDestination?
    /// A new server's details are filled in, and its first sync is waiting for
    /// the person to choose the data and tap Apply.
    var isSettingUpInitialSync = false
    /// Serializes connection edits across actor suspension points and repeated taps.
    private(set) var isUpdatingConnection = false
    @ObservationIgnored private var connectionGeneration = 0
    /// Includes the complete capabilities → optional probe chain. Changing the
    /// connection waits until none can issue another request to its old URL.
    private(set) var activeConnectionTests = 0
    /// A Save & Apply that would send as a different user, or to a different
    /// server, than this connection does. Held here — nothing applied yet —
    /// until the person adds it as one more connection or cancels
    /// (`AppModel.confirmServerChange`).
    var pendingServerChange: ServerIdentityChange?
    /// iOS 27 limited history access: the applied types HealthKit lets the
    /// app read only from a date on, by identifier, as of the last look
    /// (`refreshReadableHistory`). Empty when nothing is limited, and always
    /// before iOS 27. Drives the server page's notice.
    private(set) var readableHistory: [String: Date] = [:]
    /// True when this process opened `sync-state.json` read-only
    /// (`SyncStateStore.isReadOnly`): it existed but could not be read, which
    /// happens when iOS prewarms the app before the first unlock after a
    /// restart. The store then shows an empty configuration and saves nothing
    /// for the rest of the process, so the Connections tab and Settings say so
    /// (`StateUnreadableNotice`) and Apply is refused rather than taking a
    /// setup that would vanish. Reloading in place is not attempted: the
    /// engine's transport, the observer registration and the app's own
    /// launch flags (UserDefaults, unreadable at the same moment) were all
    /// set up from that empty state, and only a relaunch redoes all of it.
    private(set) var stateFileUnreadable = false

    init(
        id: UUID, engine: HealthSyncEngine, folder: URL?, app: AppModel,
        healthAccess: (any HealthAccessRequesting)?, capabilitiesReader: (any ServerCapabilitiesReading)?
    ) {
        self.id = id
        self.engine = engine
        self.folder = folder
        self.app = app
        self.healthAccess = healthAccess ?? engine
        self.capabilitiesReader = capabilitiesReader ?? engine
    }

    private var subscriptions: SubscriptionStore { app.subscriptions }

    // MARK: - What it is

    /// Whether data can go anywhere: the *applied* server, not a draft's.
    var isConnected: Bool { appliedConfig.serverURL != nil }
    var isPaused: Bool { appliedConfig.isPaused }

    /// Whether there is anything to sync and somewhere to sync it — on the
    /// *applied* configuration, which is what the engine runs on. The draft
    /// used to decide this, so a URL typed but not yet saved lit Sync Now
    /// against a server the engine had never been given.
    var configured: Bool {
        isConnected && !isPaused && !appliedConfig.observedTypeIdentifiers.isEmpty
    }

    /// Whether the applied server is the PulsHealth database, paired by
    /// signing in (`PulsHealthDatabase`), to a database under the viewer's
    /// domain. Derived from the applied configuration, so it ends the moment
    /// the connection points anywhere else; always shown beside its host.
    var usesPulsHealthDatabase: Bool { PulsHealthDatabase.isSignedIn(appliedConfig) }

    /// The person's own name for it, or the automatic one.
    var name: String { destination?.name ?? automaticName }

    var automaticName: String {
        let shown = isConnected ? appliedConfig : config
        if PulsHealthDatabase.isSignedIn(shown) { return String(localized: "PulsHealth server", comment: "The server PulsHealth runs, as opposed to one of the person's own") }
        return address ?? String(localized: "Server", comment: "Name of a connection that has no address yet")
    }

    /// `host[:port][/path]`, which is shown wherever the name does not say it.
    var address: String? { DatabaseSetup.databaseLabel(isConnected ? appliedConfig.serverURL : config.serverURL) }

    // MARK: - Lifecycle

    /// Reads what is stored. Sends nothing and starts nothing.
    func load() async {
        config = await engine.store.configuration
        appliedConfig = config
        stateFileUnreadable = await engine.store.isReadOnly
        await loadDestination()
    }

    private func loadDestination() async {
        let active = await engine.store.activeDestinationID
        destination = await engine.store.savedDestinations.first { $0.id == active }
    }

    /// The shortest time between two readings of a sync's progress.
    nonisolated static let refreshInterval: Duration = .milliseconds(500)

    /// Follows the engine and its log from here on.
    func follow() async {
        guard followers.isEmpty else { return }
        // Observe engine changes -> refresh the status screens.
        // At a steady pace however fast they come, with the last one never
        // lost, or a big sync keeps the main thread from everything else.
        followers.append(Task { [weak self, engine] in
            for await _ in await engine.changes() {
                await self?.refresh()
                try? await Task.sleep(for: Self.refreshInterval)
            }
        })
        // Observe event log -> live log view.
        followers.append(Task { [weak self, engine] in
            for await event in await engine.eventLog.stream() {
                guard let self else { return }
                events.append(event)
                if events.count > 1_000 { events.removeFirst(events.count - 1_000) }
            }
        })
        events = await engine.eventLog.recent(limit: 500)
        await refresh()
    }

    /// The end of a server that was removed, or never applied.
    func close() async {
        for follower in followers { follower.cancel() }
        followers = []
        await engine.stopObserving()
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    func refresh() async {
        let generation = connectionGeneration
        let active = await engine.store.activeDestinationID
        let saved = await engine.store.savedDestinations.first { $0.id == active }
        let snapshot = await engine.snapshot()
        let rawStates = await engine.store.aggregateStates
        let wakes = await engine.wakeLog.recent(limit: 1_000)
        // Every read above suspends. A completed change must not let an
        // earlier refresh repaint the old server's badge or progress.
        guard generation == connectionGeneration else { return }
        // Setting a property redraws every screen that reads it, equal or not.
        if destination != saved { destination = saved }
        if statuses != snapshot { statuses = snapshot }
        let states = Dictionary(uniqueKeysWithValues: rawStates.compactMap { key, value in
            UUID(uuidString: key).map { ($0, value) }
        })
        if aggregateStates != states {
            aggregateStates = states
            countAggregateValues()
        }
        if wakeRecords != wakes {
            // Record use even on a background launch with no connected scene.
            // Only RootView can offer a review request on a later foreground visit.
            app.reviews.recordSuccessfulSyncs(at: wakes.filter {
                $0.outcome == .completed && $0.batches > 0 && $0.bytes > 0
            }.compactMap(\.endedAt))
            wakeRecords = wakes
        }
        hasRefreshed = true
        await app.remindAboutServers()
        app.refreshBackgroundSchedule()
        settleContinuedBackfillPending(launchTimedOut: false)
    }

    private func countAggregateValues() {
        let values = appliedConfig.aggregates.reduce(0) {
            $0 + (aggregateStates[$1.id]?.valuesSent(of: $1, syncingFrom: appliedConfig.startDate) ?? 0)
        }
        if aggregateValuesSent != values { aggregateValuesSent = values }
    }

    /// Re-read how much history iOS 27 lets the app read for each applied
    /// type, and let the engine act on what moved (a widened type is
    /// re-swept — `HealthSyncEngine.refreshReadableHistory`). Forced, unlike
    /// the engine's own rate-limited calls: this runs when the app comes to
    /// the foreground, which is when someone may just have changed access
    /// in Settings, and after a permission sheet.
    func refreshReadableHistory() async {
        let observed = appliedConfig.observedTypeIdentifiers
        readableHistory = await healthAccess.refreshReadableHistory(force: true)
            .filter { observed.contains($0.key) }
    }

    /// Everything the staged configuration has to read.
    var readIdentifiers: Set<String> {
        ExportSelection(configuration: config).readAuthorizationIdentifiers
    }

    // MARK: - Applying

    /// Push the draft to the engine. Returns false when nothing was applied
    /// because the draft names a different server or user ID than this
    /// connection sends to: the prompt is raised instead, and
    /// `AppModel.confirmServerChange` makes it a connection of its own.
    ///
    /// `wholeHistory` marks an apply whose backfill is every enabled type from
    /// the start date — a server's first sync — as opposed to a type or two
    /// added in the Raw Samples picker.
    @discardableResult
    func applyConfiguration(
        syncNewTypes: Bool = false, serverChangeConfirmed: Bool = false, wholeHistory: Bool = false,
        clearAuthToken: Bool = false
    ) async -> Bool {
        // Other screens share this draft. Their plain Save must not silently
        // commit a new database without the Sync screen's first-backfill Apply.
        guard !isSettingUpInitialSync || wholeHistory else {
            app.lastErrorMessage = String(localized: "Finish setting up your server on the Connections tab and tap Apply to start its first sync.", comment: "Connections and Apply are a tab and a button of the app")
            return false
        }
        guard connectionEditCanStart() else { return false }
        let submitted = config
        if submitted.serverURL != nil {
            let policy = await subscriptions.currentPolicy(forServer: id)
            guard policy.allows(submitted) else {
                app.showPro(.syncTypes)
                return false
            }
        }
        guard connectionEditCanStart() else { return false }
        isUpdatingConnection = true
        defer { isUpdatingConnection = false }
        // Nothing applied now would be saved (the store is read-only this
        // process), and the empty configuration on screen is not the real one.
        guard !stateFileUnreadable else {
            app.lastErrorMessage = StateUnreadableNotice.message
            return false
        }
        let identity = ServerIdentity(configuration: submitted)
        let current = ServerIdentity(configuration: appliedConfig)
        guard current == nil || identity != nil else {
            app.lastErrorMessage = String(localized: "This connection needs a server address. To stop sending to it, remove the connection.")
            return false
        }
        if let other = app.server(matching: identity), other !== self {
            app.lastErrorMessage = String(localized: "You already have a connection to this server as this user: \(other.name).", comment: "%@ is the name of the connection")
            return false
        }
        // Nothing is lost by putting a server where there is none.
        let confirmed = serverChangeConfirmed || (current == nil && identity != nil)
        if !confirmed, let change = await engine.serverIdentityChange(applying: submitted)
            ?? Self.change(from: current, to: identity) {
            pendingServerChange = change
            return false
        }
        let previousProfile = await engine.store.configuration.userProfilePayload
        guard await engine.configure(submitted, confirmServerIdentity: confirmed, clearAuthToken: clearAuthToken) else {
            app.lastErrorMessage = String(localized: "The connection could not be saved. Wait for any sync or connection request to finish, then try again.")
            await engine.eventLog.log(.warn, "Server change was not applied")
            return false
        }
        if appliedConfig.serverURL != submitted.serverURL || appliedConfig.authToken != submitted.authToken
            || appliedConfig.userID != submitted.userID {
            clearConnectionStatus()
        } else {
            connectionGeneration += 1
        }
        appliedConfig = await engine.store.configuration
        config = appliedConfig
        isSettingUpInitialSync = false
        app.lastErrorMessage = nil
        await engine.eventLog.log(.info, "Server settings applied")
        Task { await refreshServerCapabilities() }
        // User identity is independent of workout availability. Send it as its
        // own tiny batch so Save & Apply updates the server immediately even when
        // there are no new workouts to carry a profile line — unless there is
        // nothing to say: an install that never had a profile (a reinstall
        // pairing with its old server, above all) must not clear the one the
        // server already holds (`ProfilePayload.shouldUpload`).
        let profile = config.userProfilePayload
        let destinationID = await engine.store.activeDestinationID
        let clearKey = destinationID.map(AppModel.profileClearKey)
        let clearPending = clearKey.map { app.defaults.bool(forKey: $0) } ?? false
        if config.serverURL != nil, config.authToken != nil, !config.isPaused,
           current == identity || !profile.isEmpty,
           ProfilePayload.shouldUpload(profile, replacing: previousProfile, clearPending: clearPending) {
            do {
                try await engine.syncProfile(reason: .manual)
                if let clearKey { app.defaults.set(false, forKey: clearKey) }
            } catch {
                // A clear that did not arrive is remembered for the next Apply;
                // a filled profile needs no flag, it is always sent.
                if profile.isEmpty, let clearKey {
                    app.defaults.set(true, forKey: clearKey)
                }
                app.lastErrorMessage = error.localizedDescription
            }
        }
        // Apply/Save is the one place the app asks HealthKit for access. Request
        // it before reading so a newly enabled type doesn't fail its first sync.
        await app.requestAccessForEnabledTypesIfNeeded(for: self)
        // The sheet may just have limited what can be read (iOS 27). The
        // engine records it before the backfill below reads anything, which
        // is what lets a later widening be noticed.
        await refreshReadableHistory()
        // Whether the backfill below will run at all — decided here, before
        // the observer is registered, because a whole-history backfill may
        // start in a task of its own (iOS 26, below) after the wake that
        // registration triggers: the engine is told it is coming so that wake
        // does not take its types first. Priming it for a backfill the
        // `isSyncingAll` gate then refuses would only defer those types.
        let backfillWillRun = syncNewTypes && configured && config.authToken != nil
            && !isSyncingAll && !continuedBackfillPending
        if backfillWillRun, wholeHistory { await engine.expectBackfill() }
        await healthAccess.startObserving()
        await refresh()

        guard syncNewTypes, configured, config.authToken != nil else { return true }
        // Types enabled but never synced (no anchor) start backfilling right
        // away so they appear live on the dashboard instead of "not synced".
        let newTypes = statuses
            .filter {
                !HealthTypeCatalog.isActivitySummary($0.id)
                    && $0.state.anchorData == nil
                    && $0.activity == .idle
            }
            .map(\.id)
        // Enabled aggregate configs that have never computed a bucket start
        // backfilling right away too.
        let newAggregates = config.aggregates
            .filter { $0.enabled && aggregateStates[$0.id]?.computedThrough == nil }
            .map(\.id)
        let activitySummaryState = await engine.store.activitySummaryState
        let newRings = config.enabledTypes.contains(HealthTypeCatalog.activitySummaryIdentifier)
            && activitySummaryState.computedThrough == nil
        guard !newTypes.isEmpty || !newAggregates.isEmpty || newRings else { return true }
        // Checked after the last await above, so nothing can start a sync
        // between this and `isSyncingAll = true` below; and only once there is
        // new work, so an Apply that enabled nothing new says nothing.
        guard !isSyncingAll, !continuedBackfillPending else {
            app.lastErrorMessage = String(localized: "A sync is running. The history of the new types is sent on the next Sync Now.", comment: "Sync Now is a button")
            return true
        }

        // The whole history is the largest data movement an install makes, and
        // it used to stop the moment the user left the app: iOS suspended it
        // and every later wake crawled through the rest a few pages at a time.
        // On iOS 26 run it as the continued-processing task Start Initial
        // Backfill uses, which keeps going with system progress UI. That task
        // runs `syncAllEnabled(.backfill)`: rings, aggregates and every type,
        // which on a whole-history apply is exactly the new work above.
        if wholeHistory, #available(iOS 26.0, *), submitContinuedBackfill() {
            return true
        }
        // This is usually the largest data movement of an install, so it runs
        // inside a wake like every other entry point (X-Wake-ID on its batches,
        // a Background Activity record) and under the same isSyncingAll gate as
        // Send History Now, so the two cannot run 4-wide on top of each
        // other.
        isSyncingAll = true
        Task {
            defer { isSyncingAll = false }
            let wake = await engine.beginWake(.manual, detail: "apply: backfill newly enabled types")
            let finished = await BackgroundExecution.run("PulsHealth backfill") { [healthAccess] in
                await WakeScope.$current.withValue(wake) {
                    await withTaskGroup(of: Void.self) { group in
                        if !newTypes.isEmpty {
                            group.addTask { await healthAccess.syncTypes(newTypes, reason: .backfill) }
                        }
                        if !newAggregates.isEmpty {
                            group.addTask {
                                for id in newAggregates {
                                    await healthAccess.syncAggregate(configID: id, reason: .backfill)
                                }
                            }
                        }
                        if newRings {
                            group.addTask { await healthAccess.syncActivitySummary(reason: .backfill) }
                        }
                    }
                }
            }
            await engine.finishWake(wake, outcome: finished ? .completed : .expired)
        }
        return true
    }

    private static func change(from current: ServerIdentity?, to next: ServerIdentity?) -> ServerIdentityChange? {
        guard let current, let next, current != next else { return nil }
        return ServerIdentityChange(from: current, to: next)
    }

    /// Pairing a database after onboarding must start its first backfill now,
    /// with continued processing on supported iOS versions.
    @discardableResult
    func applyDatabaseConfiguration() async -> Bool {
        let firstConnection = isSettingUpInitialSync || (appliedConfig.serverURL == nil && config.serverURL != nil)
        return await applyConfiguration(
            syncNewTypes: firstConnection, wholeHistory: firstConnection, clearAuthToken: config.authToken == nil)
    }

    /// Commits the Connections tab's staged draft: pushes it to the engine and starts
    /// backfilling newly enabled types/aggregates. Mirrors Settings' Save & Apply.
    func applyChanges() async {
        await applyConfiguration(syncNewTypes: true)
    }

    /// The server has already saved this account edit. Update only the applied
    /// profile, preserving unrelated settings drafts and without starting a
    /// sync or requesting Health permissions.
    func updateAppliedProfile(_ profile: AccountProfile) async -> Bool {
        guard connectionEditCanStart(), !stateFileUnreadable else { return false }
        isUpdatingConnection = true
        defer { isUpdatingConnection = false }
        var updated = appliedConfig
        updated.userName = profile.name
        updated.userEmail = profile.email
        updated.userDateOfBirth = profile.dateOfBirth
        updated.userBiologicalSex = profile.biologicalSex
        guard await engine.configure(updated) else { return false }
        appliedConfig = await engine.store.configuration
        if ServerIdentity(configuration: config) == ServerIdentity(configuration: appliedConfig) {
            config.userName = profile.name
            config.userEmail = profile.email
            config.userDateOfBirth = profile.dateOfBirth
            config.userBiologicalSex = profile.biologicalSex
        }
        return true
    }

    // MARK: - The connection

    @discardableResult
    func rename(_ name: String) async -> Bool {
        guard !isUpdatingConnection, let destination else { return false }
        guard !stateFileUnreadable else { app.lastErrorMessage = StateUnreadableNotice.message; return false }
        isUpdatingConnection = true
        defer { isUpdatingConnection = false }
        do {
            try await engine.store.renameDestination(id: destination.id, name: name)
            connectionGeneration += 1
            await refresh()
            app.lastErrorMessage = nil
            return true
        } catch {
            app.lastErrorMessage = error.localizedDescription
            return false
        }
    }

    /// Nothing more is sent until `resume`. A sync that is running stops at
    /// the page it is on.
    func pause() async {
        await engine.setPaused(true)
        await pauseChanged()
        await engine.store.persistNow()
    }

    /// Goes on where it stopped, with what was recorded meanwhile.
    func resume() async {
        guard (await subscriptions.currentPolicy(forServer: id)).allows(appliedConfig) else {
            app.showPro(.syncTypes)
            return
        }
        await engine.setPaused(false)
        await pauseChanged()
        await app.requestAccessForEnabledTypesIfNeeded(for: self)
        if app.authorizationRequested { await healthAccess.startObserving() }
        Task { await refreshServerCapabilities() }
        Task { await syncNow(trigger: "resume") }
    }

    private func pauseChanged() async {
        let isPaused = await engine.store.configuration.isPaused
        config.isPaused = isPaused
        appliedConfig.isPaused = isPaused
    }

    /// Forgets this server's key and progress on the iPhone. What it has already
    /// stays there. `AppModel.remove` drops it from the list.
    func disconnect() async -> Bool {
        guard connectionEditCanStart(), let destination else { return false }
        guard !stateFileUnreadable else {
            app.lastErrorMessage = StateUnreadableNotice.message
            return false
        }
        isUpdatingConnection = true
        defer { isUpdatingConnection = false }
        do {
            try await engine.unpairDestination(id: destination.id)
            app.defaults.removeObject(forKey: AppModel.profileClearKey(destination.id))
            isSettingUpInitialSync = false
            pendingServerChange = nil
            clearConnectionStatus()
            await load()
            await healthAccess.startObserving()
            await refresh()
            app.lastErrorMessage = nil
            await engine.eventLog.log(.info, "Server removed from this iPhone; uploaded data unchanged")
            return true
        } catch {
            app.lastErrorMessage = error.localizedDescription
            await engine.eventLog.log(.warn, "The server could not be removed")
            return false
        }
    }

    private func connectionEditCanStart() -> Bool {
        guard !isUpdatingConnection else { return false }
        guard activeConnectionTests == 0 else {
            app.lastErrorMessage = String(localized: "A connection test is running. Nothing changed. Wait for it to finish, then try again.")
            return false
        }
        guard !isSyncingAll, !continuedBackfillPending else {
            app.lastErrorMessage = String(localized: "A sync is running or waiting to start. Wait for it to finish, then try again.")
            return false
        }
        return true
    }

    private func clearConnectionStatus() {
        connectionGeneration += 1
        serverCapabilities = nil
        serverStats = [:]
        serverStatsError = nil
        lastConnectionTest = nil
    }

    // MARK: - The plan

    /// As of the last check, for what is on screen. A run asks again.
    private var policy: SyncAccessPolicy { subscriptions.policy(forServer: id) }

    /// Every type the person's servers send once `configuration` is applied here.
    private func plannedTypes(_ configuration: SyncConfiguration) -> Set<String> {
        configuration.observedTypeIdentifiers.union(policy.typesElsewhere)
    }

    /// Rejects additions beyond Free's distinct-type allowance, while allowing
    /// removals from an older over-limit selection and raw/aggregate overlap.
    func planAllows(_ proposed: SyncConfiguration) -> Bool {
        policy.allows(proposed) || proposed.observedTypeIdentifiers.isSubset(of: config.observedTypeIdentifiers)
    }

    /// The same, showing the plans when it does not.
    func acceptSyncTypeSelection(_ proposed: SyncConfiguration) -> Bool {
        guard planAllows(proposed) else {
            app.showPro(.syncTypes)
            return false
        }
        return true
    }

    func setSyncRawTypes(_ types: Set<String>) {
        var proposed = config
        proposed.enabledTypes = types
        if acceptSyncTypeSelection(proposed) { config.enabledTypes = types }
    }

    func syncTypeRequiresPro(_ identifier: String) -> Bool {
        !config.observedTypeIdentifiers.contains(identifier)
            && policy.typesOverLimit(config.observedTypeIdentifiers.union([identifier])) > 0
    }

    func setSyncStartDate(_ date: Date) {
        // Keep the requested date as an unapplied draft. Free's engine policy
        // and the picker display still clamp history until Pro is verified.
        config.startDate = date
        if !subscriptions.hasPro, !SyncAccessPolicy.free.allowsExport(start: date) {
            app.showPro(.syncHistory)
        }
    }

    var syncProContext: ProContext {
        plannedTypes(appliedConfig).count > 5 ? .syncTypes : .syncHistory
    }

    var syncPausedByPlan: Bool { !isPaused && !policy.allows(appliedConfig) }

    var syncPlanNotice: String? {
        guard syncPausedByPlan else { return nil }
        let count = plannedTypes(appliedConfig).count
        return policy.typesElsewhere.isEmpty
            ? String(localized: "\(count) health data types selected. Free sync includes 5.",
                     comment: "Free: the plan that costs nothing. 5 is its limit of types.").withLocalDigits
            : String(localized: "\(count) health data types selected across your servers. Free sync includes 5.",
                     comment: "Free: the plan that costs nothing. 5 is its limit of types.").withLocalDigits
    }

    // MARK: - Staged changes

    /// Whether anything waits for Apply.
    var needsApply: Bool { hasPendingChanges || isSettingUpInitialSync }

    /// True while the Connections tab's draft differs from what's applied to the
    /// engine. Scoped to the fields its pickers edit (raw types, aggregates,
    /// workout routes) so Settings-only edits don't trip the Apply bar. Drives
    /// the pending-changes bar on the Connections tab.
    var hasPendingChanges: Bool {
        config.enabledTypes != appliedConfig.enabledTypes
            || config.aggregates != appliedConfig.aggregates
            || config.includeWorkoutRoutes != appliedConfig.includeWorkoutRoutes
            || config.includeWorkoutEnhancedData != appliedConfig.includeWorkoutEnhancedData
    }

    /// The Settings twin of `hasPendingChanges`: true while a field Settings
    /// or its Profile page edits differs from what's applied. Settings shows its
    /// Save & Apply only then — including for User edits left unsaved when
    /// that page was popped.
    var hasPendingSettingsChanges: Bool {
        config.startDate != appliedConfig.startDate
            || config.maxConcurrentTypes != appliedConfig.maxConcurrentTypes
            || config.batchSize != appliedConfig.batchSize
            || config.userID != appliedConfig.userID
            || config.userName != appliedConfig.userName
            || config.userEmail != appliedConfig.userEmail
            || config.userDateOfBirth != appliedConfig.userDateOfBirth
            || config.userBiologicalSex != appliedConfig.userBiologicalSex
    }

    /// Short description of what's staged, e.g. "2 raw types · 1 aggregated
    /// type": a type counts once however many of its aggregates changed.
    var pendingChangesSummary: String {
        var parts: [String] = []
        let rawDelta = config.enabledTypes.symmetricDifference(appliedConfig.enabledTypes).count
        if rawDelta > 0 {
            parts.append(String(
                localized: "\(rawDelta) raw types",
                comment: "Changes waiting for Apply: health data types whose single measurements are sent"))
        }
        let aggregated = AggregateList.changedTypes(from: appliedConfig.aggregates, to: config.aggregates).count
        if aggregated > 0 {
            parts.append(String(
                localized: "\(aggregated) aggregated types",
                comment: "Changes waiting for Apply: health data types sent as totals or averages"))
        }
        if config.includeWorkoutRoutes != appliedConfig.includeWorkoutRoutes {
            parts.append(String(localized: "workout routes", comment: "Changes waiting for Apply, in a list such as: 2 raw types · workout routes"))
        }
        if config.includeWorkoutEnhancedData != appliedConfig.includeWorkoutEnhancedData {
            parts.append(String(localized: "enhanced workout data", comment: "Changes waiting for Apply, in a list such as: 2 raw types · enhanced workout data"))
        }
        return parts.isEmpty ? String(localized: "configuration", comment: "Changes waiting for Apply, when nothing more exact can be said") : parts.joined(separator: " · ")
    }

    // MARK: - Syncing

    /// Sync Now, pull-to-refresh, and every server's share of a foreground pass.
    func syncNow(trigger: String) async {
        // Server or not: Explore and Export read under the same limits, and
        // a widened type has to be re-swept before this sync claims it.
        await refreshReadableHistory()
        guard !isPaused else { return }
        // observedTypeIdentifiers: an aggregate-only setup (no raw types) still syncs.
        // Not while a continued backfill is submitted but not yet running:
        // it is about to sweep every type itself.
        guard (await subscriptions.currentPolicy(forServer: id)).allows(appliedConfig) else {
            if trigger != "foreground" { app.showPro(syncProContext) }
            return
        }
        guard !isUpdatingConnection, !isSyncingAll, !continuedBackfillPending, config.serverURL != nil,
              !config.observedTypeIdentifiers.isEmpty else { return }
        isSyncingAll = true
        defer { isSyncingAll = false }
        // "foreground" = scenePhase became active; everything else (Sync Now,
        // pull-to-refresh) is user-driven.
        let wakeTrigger: WakeTrigger = trigger == "foreground" ? .foreground : .manual
        let wake = await engine.beginWake(wakeTrigger, detail: trigger)
        // Leaving the app mid-sync used to freeze it where it stood; this buys
        // the run iOS's background grace period and ends it cleanly after.
        let finished = await BackgroundExecution.run("PulsHealth sync") { [engine] in
            await WakeScope.$current.withValue(wake) {
                await engine.syncAllEnabled(reason: .incremental)
            }
        }
        await engine.finishWake(wake, outcome: finished ? .completed : .expired)
    }

    /// The periodic catch-up, for every server but the first, which the
    /// scheduler runs itself. Cancelled when iOS takes the time back.
    func catchUpInBackground(_ trigger: WakeTrigger) async {
        guard configured, await engine.isHealthDataAccessible() else { return }
        let wake = await engine.beginWake(trigger, detail: trigger == .backgroundRefresh ? "refresh" : "catch-up sync")
        await WakeScope.$current.withValue(wake) { await engine.syncAllEnabled(reason: .incremental) }
        await engine.store.persistNow()
        await engine.finishWake(wake, outcome: Task.isCancelled ? .expired : .completed)
    }

    func startBackfill() async {
        guard !isPaused else { return }
        guard (await subscriptions.currentPolicy(forServer: id)).allows(appliedConfig) else { app.showPro(syncProContext); return }
        guard !isUpdatingConnection, !app.dataRequests.isBusy else { return }
        guard !isSyncingAll else { return }
        // A continued backfill submitted or running already sweeps every type;
        // a second one would run alongside it (the button is disabled on
        // `backfillActive` too — this is the model's own guard).
        guard !continuedBackfillPending, typesBackfilling == 0 else {
            app.lastErrorMessage = String(localized: "Your history is already being sent. It continues in the background.", comment: "History: the health data recorded so far")
            return
        }
        // iOS 26: run as a continued-processing task so the backfill keeps going
        // with system progress UI if the user backgrounds the app (that path
        // records its own wake).
        if #available(iOS 26.0, *), submitContinuedBackfill() {
            return
        }
        isSyncingAll = true
        defer { isSyncingAll = false }
        let wake = await engine.beginWake(.manual, detail: "foreground backfill")
        let finished = await BackgroundExecution.run("PulsHealth backfill") { [engine] in
            await WakeScope.$current.withValue(wake) {
                await engine.syncAllEnabled(reason: .backfill)
            }
        }
        await engine.finishWake(wake, outcome: finished ? .completed : .expired)
    }

    func syncOne(_ identifier: String) async {
        guard !isUpdatingConnection else { return }
        if HealthTypeCatalog.isActivitySummary(identifier) {
            await engine.syncActivitySummary(reason: .manual)
        } else {
            await engine.sync(type: identifier, reason: .manual)
        }
    }

    /// Pull /v1/stats so type detail screens can confirm device and server agree.
    func refreshServerStats() async {
        let generation = connectionGeneration
        do {
            let stats = try await engine.serverStats()
            guard generation == connectionGeneration else { return }
            serverStats = Dictionary(
                stats.map { ($0.type, $0) }, uniquingKeysWith: { a, _ in a })
            serverStatsError = nil
        } catch {
            guard generation == connectionGeneration else { return }
            serverStatsError = error.localizedDescription
        }
    }

    func reconcile(_ identifier: String) async {
        guard !isUpdatingConnection, !reconciling.contains(identifier) else { return }
        reconciling.insert(identifier)
        defer { reconciling.remove(identifier) }
        do {
            _ = try await engine.reconcile(type: identifier)
            await refreshServerStats()
            await refresh()
        } catch {
            app.lastErrorMessage = error.localizedDescription
        }
    }

    /// Clears both the engine's persisted ring buffer and the on-screen list —
    /// the list is a separate array fed by the event stream, so clearing only
    /// the actor left the activity log unchanged until the next launch.
    func clearEvents() async {
        await engine.eventLog.clear()
        events = []
    }

    /// True while any raw type, aggregate, or the rings are mid-run. Gates the
    /// reset buttons: a reset under a running sync is silently undone by that
    /// run's next state write (see `HealthSyncEngine.resetType`).
    var anySyncActive: Bool {
        statuses.contains { $0.activity.isRunning }
    }

    /// True while a backfill is running by any path — the in-app one
    /// (`isSyncingAll`) or the iOS 26 continued-processing task, which runs
    /// outside this model and only shows up through the engine's activities.
    var backfillActive: Bool {
        isSyncingAll || continuedBackfillPending || typesBackfilling > 0
    }

    /// Whether the benchmark should wait for this server
    /// (`AppModel.benchmarkWaitsForSync`).
    var isSendingHistory: Bool {
        backfillActive && !Self.isFailing(statuses: statuses, aggregates: aggregateStates.values)
    }

    /// Whether anything sent here has failed and not gone through since.
    /// `lastError` stays until that type's or aggregate's next success, so this
    /// does not flicker while a server that is down is tried again and again.
    static func isFailing(
        statuses: [TypeSyncStatus], aggregates: some Sequence<AggregateSyncState>
    ) -> Bool {
        statuses.contains { $0.state.lastError != nil } || aggregates.contains { $0.lastError != nil }
    }

    /// Whether asking for an App Store review now would interrupt something, or
    /// come while this server needs the person.
    var blocksReviewRequests: Bool {
        if isSettingUpInitialSync || stateFileUnreadable || pendingServerChange != nil
            || hasPendingChanges || hasPendingSettingsChanges { return true }
        return !isPaused && (backfillActive || statuses.contains { $0.activity == .syncing }
            || typesFailed > 0 || aggregateStates.values.contains { $0.lastError != nil })
    }

    // MARK: - Continued backfill (iOS 26)

    /// How long a submitted continued backfill may take to show up at all
    /// (a wake record) before the pending flag is dropped. The request uses
    /// the `.fail` strategy, so iOS either runs it at once or refuses the
    /// submission; this only keeps a task iOS dropped without a word from
    /// disabling Sync Now for the rest of the session.
    private static let continuedBackfillLaunchTimeout: Duration = .seconds(120)

    /// Submits the continued-processing backfill and marks it pending. False,
    /// and nothing marked, when iOS refuses it, or while another server's
    /// history is being sent (iOS runs one such task) — the caller then runs
    /// the backfill in the app instead.
    @available(iOS 26.0, *)
    private func submitContinuedBackfill() -> Bool {
        let submittedAt = Date()
        guard !app.servers.contains(where: { $0 !== self && $0.backfillActive }),
              app.scheduler.startContinuedBackfill(engine: engine) else { return false }
        continuedBackfillPending = true
        continuedBackfillSubmittedAt = submittedAt
        Task { [weak self] in
            try? await Task.sleep(for: ServerModel.continuedBackfillLaunchTimeout)
            guard let self, self.continuedBackfillSubmittedAt == submittedAt else { return }
            await self.refresh()
            self.settleContinuedBackfillPending(launchTimedOut: true)
        }
        return true
    }

    /// Drops `continuedBackfillPending` once the continued backfill has shown
    /// up: a type is backfilling, or its wake (started after the submission)
    /// has ended, or — after the launch timeout — it never recorded a wake.
    /// A wake still running with no type backfilling yet (the rings and
    /// aggregate phases come first) keeps it pending.
    private func settleContinuedBackfillPending(launchTimedOut: Bool) {
        guard continuedBackfillPending, let submittedAt = continuedBackfillSubmittedAt else { return }
        let runs = wakeRecords.filter { $0.trigger == .backgroundContinued && $0.startedAt >= submittedAt }
        let ended = runs.contains { $0.outcome != .running }
        let neverLaunched = launchTimedOut && runs.isEmpty
        guard typesBackfilling > 0 || ended || neverLaunched else { return }
        continuedBackfillPending = false
        continuedBackfillSubmittedAt = nil
    }

    // MARK: - Resets

    func resetType(_ identifier: String) async {
        let name = HealthTypeCatalog.localizedName(for: identifier)
        guard await engine.resetType(identifier) else {
            app.lastErrorMessage = String(localized: "\(name) is syncing right now. Wait for it to finish, then reset.", comment: "%@ is a health data type, such as Heart Rate")
            return
        }
        await engine.eventLog.log(
            .warn, type: identifier,
            HealthTypeCatalog.isActivitySummary(identifier)
                ? "Activity rings reset — next sync recomputes from the start date"
                : "Anchor reset — next sync re-exports from start date")
        await refresh()
    }

    func resetAll() async {
        guard await engine.resetAll() else {
            app.lastErrorMessage = String(localized: "A sync is in progress. Wait for it to finish, then reset.")
            return
        }
        await engine.eventLog.log(.warn, "All anchors reset")
        await refresh()
    }

    /// Clears the watermark so the next sync recomputes the whole series.
    func resetAggregate(id: UUID) async {
        let aggregate = config.aggregates.first { $0.id == id }
        guard await engine.resetAggregate(configID: id) else {
            app.lastErrorMessage = String(localized: "PulsHealth is computing this now. Try again when it is done.")
            return
        }
        await engine.eventLog.log(
            .warn, type: aggregate?.typeIdentifier,
            "Aggregate \(aggregate?.logLabel.lowercasedFirst ?? id.uuidString) reset — the next sync computes it from the start")
        await refresh()
    }

    // MARK: - What the server offers

    /// Reconciliation compares `GET /v1/digest` and `GET /v1/uuids`; both must
    /// be advertised. Unknown capabilities hide the controls.
    var serverSupportsReconciliation: Bool {
        serverCapabilities?.supportsReconciliation ?? false
    }

    /// The per-type "Server" rows come from `GET /v1/stats`.
    var serverSupportsStats: Bool {
        serverCapabilities?.supportsStats ?? false
    }

    /// Re-reads the server's capabilities. A definitive "no such
    /// endpoint" (404/405, or a body that is not capabilities JSON) clears the
    /// last answer; a transient failure (offline, 5xx) keeps it, so a flaky
    /// network does not make the reconciliation controls flicker.
    func refreshServerCapabilities() async {
        let generation = connectionGeneration
        let target = appliedConfig
        // A paused server is not contacted at all.
        guard !target.isPaused else { return }
        guard target.serverURL != nil, target.authToken != nil else {
            serverCapabilities = nil
            return
        }
        let capabilities: ServerCapabilities?
        do {
            capabilities = try await capabilitiesReader.serverCapabilities()
        } catch TransportError.serverError(let status, _) where status == 404 || status == 405 {
            capabilities = nil
        } catch is DecodingError {
            capabilities = nil
        } catch {
            // Transient: keep the last known capabilities.
            return
        }
        guard generation == connectionGeneration,
              appliedConfig.serverURL == target.serverURL,
              appliedConfig.authToken == target.authToken,
              appliedConfig.userID == target.userID else { return }
        serverCapabilities = capabilities
    }

    /// Tests a server URL + token *without saving them* — the server screen
    /// calls this with the entered, not-yet-applied values. Nothing is
    /// persisted, and capabilities of an unapplied destination never affect
    /// the feature gates for the database that is actually syncing.
    ///
    /// `userID` is the one the entered values would sync as — the draft's,
    /// unless a pairing code staged a different one alongside them
    /// (`ServerFieldsDraft.connectionTestUserID`).
    func testConnection(url: URL, token: String, userID: String? = nil, session: URLSession? = nil) async -> ConnectionTestResult {
        guard !isUpdatingConnection else {
            return .unreachable(String(localized: "The server connection is changing. Wait for it to finish, then test again."))
        }
        activeConnectionTests += 1
        defer { activeConnectionTests -= 1 }
        let generation = connectionGeneration
        let testedUserID = userID ?? config.userID
        let deviceID = await engine.store.deviceID
        let tester = ConnectionTester(
            baseURL: url, authToken: token, userID: testedUserID, deviceID: deviceID, session: session)
        let result = await tester.run()
        if generation == connectionGeneration {
            lastConnectionTest = ConnectionTestRecord(url: url, result: result, at: Date())
        }
        return result
    }

    // MARK: - Asking others for their data

    /// Whether Request data can send here: the server says that this key may
    /// invite, and it is one the person runs. A paused server is not contacted at all.
    var canInvite: Bool {
        isConnected && !isPaused && !usesPulsHealthDatabase
            && serverCapabilities?.supports(ServerCapabilities.Feature.invitations) == true
    }

    /// The server takes nothing from this phone any more: whoever runs it
    /// stopped it.
    var isRefused: Bool {
        guard appliedConfig.isSetUpByLink else { return false }
        return (statuses.compactMap(\.state.failureKind) + aggregateStates.values.compactMap(\.failureKind))
            .contains(where: \.isRefusal)
    }

    /// The server's host, when only a phone on the same network can reach it.
    var localHost: String? {
        appliedConfig.serverURL?.host().flatMap { ServerURLValidation.isLocalNetworkHost($0) ? $0 : nil }
    }

    // MARK: - Derived totals

    /// Every enabled type has completed at least one sync and not one of them
    /// returned a single sample.
    ///
    /// This exists because HealthKit never reports a read *denial*. Once the
    /// permission sheet has been shown, `statusForAuthorizationRequest` answers
    /// `.unnecessary` whether the user allowed everything or denied everything,
    /// and a denied read returns an empty result set rather than an error — so
    /// `needsAuthorization` goes false, no type is ever marked `.failed`, and
    /// the app happily reports success while uploading nothing, forever. The
    /// only signal left is the outcome, which is what this reads.
    ///
    /// It is a heuristic, not a verdict: a phone with no recorded health data
    /// looks identical. The copy it drives says so rather than accusing.
    var readsLookBlocked: Bool {
        let observed = statuses.filter { !HealthTypeCatalog.isActivitySummary($0.id) }
        guard !observed.isEmpty else { return false }
        // Only judge once every type has actually run — mid-backfill counts are
        // legitimately zero.
        guard observed.allSatisfy({ $0.state.lastSyncAt != nil }) else { return false }
        return observed.allSatisfy { $0.state.samplesDelivered == 0 }
    }

    var lastSync: Date? { statuses.compactMap(\.state.lastSyncAt).max() }
    /// Samples and aggregates together, so that it moves in every part of a sync.
    var totalValues: Int { statuses.reduce(aggregateValuesSent) { $0 + $1.state.samplesSent } }
    var totalBytes: Int {
        statuses.reduce(0) { $0 + $1.state.totalBytesUploaded }
            + aggregateStates.values.reduce(0) { $0 + $1.totalBytesUploaded }
    }
    var typesBackfilling: Int { statuses.filter { $0.activity == .backfilling }.count }
    var typesFailed: Int { statuses.filter { $0.state.lastError != nil }.count }
    var backfillRemaining: TimeInterval? {
        let remaining = statuses.compactMap(\.estimatedSecondsRemaining)
        return remaining.isEmpty ? nil : remaining.max()
    }
}

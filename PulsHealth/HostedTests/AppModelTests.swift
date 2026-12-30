import Foundation
import XCTest
import SwiftUI
import Security
import os
import StoreKitTest
import PulsHealthSync
@testable import PulsHealth

/// `AppModel`'s state machine: whether the first-run flow shows, what its
/// Health page holds back, what reaches the engine and when (Apply), and
/// where an incoming pairing link waits. CLAUDE.md, "First run only, it
/// applies nothing until the last page, and its Health page cannot be
/// skipped".
///
/// Each model gets an engine over a temporary directory, a defaults suite
/// of its own, a scheduler whose identifiers iOS refuses, and
/// `FakeHealthAccess` for the permission sheets — so nothing here touches
/// the test host's own model, and no sheet ever comes up. Waits poll for a
/// condition and assert order, never elapsed time.
@MainActor
final class AppModelTests: XCTestCase {
    /// HealthKit's permission state for the types a test asks about: every
    /// type starts undetermined, and a request determines what it asked for —
    /// except the types the sheet leaves off (`unlisted`, iOS 26's blood
    /// pressure) or all of them when the answer is iOS 27's Don't Allow on the
    /// history page.
    actor FakeHealthAccess: HealthAccessRequesting {
        private(set) var determined: Set<String> = []
        private(set) var requests: [[String]] = []
        private(set) var syncedTypes: [String] = []
        var answer: HealthAccessRequestOutcome = .answered
        var unlisted: Set<String> = []
        private var pauseNext = false
        private var pausedRequest: CheckedContinuation<Void, Never>?
        var hasPausedRequest: Bool { pausedRequest != nil }

        func pauseNextRequest() { pauseNext = true }
        func resumeRequest() {
            pausedRequest?.resume()
            pausedRequest = nil
        }

        func set(answer: HealthAccessRequestOutcome) { self.answer = answer }
        func set(unlisted: Set<String>) { self.unlisted = unlisted }

        /// What each request said about workout routes, nil where it left them
        /// to the server's configuration.
        private(set) var routeAnswers: [Bool?] = []
        private var routesDetermined = false

        private func asksForRoutes(_ identifiers: [String], _ includeRoutes: Bool?) -> Bool {
            includeRoutes == true && identifiers.contains(HealthTypeCatalog.workoutIdentifier)
        }

        func authorizationNeeded(for identifiers: [String], includeRoutes: Bool?) -> Bool {
            !Set(identifiers).isSubset(of: determined)
                || (asksForRoutes(identifiers, includeRoutes) && !routesDetermined)
        }

        func requestAuthorization(
            for identifiers: [String], includeRoutes: Bool?
        ) async -> HealthAccessRequestOutcome {
            requests.append(identifiers)
            routeAnswers.append(includeRoutes)
            if pauseNext {
                pauseNext = false
                await withCheckedContinuation { pausedRequest = $0 }
            }
            if answer == .answered {
                determined.formUnion(Set(identifiers).subtracting(unlisted))
                if asksForRoutes(identifiers, includeRoutes) { routesDetermined = true }
            }
            return answer
        }

        func startObserving() {}
        func refreshReadableHistory(force: Bool) -> [String: Date] { [:] }
        private var holdsSync = false
        private var heldSync: CheckedContinuation<Void, Never>?

        func holdNextSync() { holdsSync = true }
        func releaseSync() {
            holdsSync = false
            heldSync?.resume()
            heldSync = nil
        }

        func syncTypes(_ identifiers: [String], reason: SyncReason) async {
            syncedTypes += identifiers
            if holdsSync { await withCheckedContinuation { heldSync = $0 } }
        }
        func syncAggregate(configID: UUID, reason: SyncReason) {}
        func syncActivitySummary(reason: SyncReason) {}
    }

    /// Configuration tests never make a real capability request or acquire an
    /// engine request lease just because Apply refreshes its feature gates.
    private struct NoCapabilities: ServerCapabilitiesReading {
        func serverCapabilities() async throws -> ServerCapabilities {
            throw TransportError.notConfigured
        }
    }

    private let user = "5ea4d000-0000-4000-8000-0000000000aa"
    private let otherUser = "5ea4d000-0000-4000-8000-0000000000bb"
    private let mine = URL(string: "https://mine.example.test")!
    private let second = URL(string: "https://second.example.test")!
    private let steps = "HKQuantityTypeIdentifierStepCount"
    private let heartRate = "HKQuantityTypeIdentifierHeartRate"

    private var cleanups: [() async -> Void] = []

    override func tearDown() async throws {
        for cleanup in cleanups.reversed() { await cleanup() }
        cleanups = []
        try await super.tearDown()
    }

    private struct Harness {
        let model: AppModel
        let engine: HealthSyncEngine
        let defaults: UserDefaults
        let access: FakeHealthAccess
        let directory: URL
        let tokens: InMemoryTokenStore
    }

    /// A model over fresh state. `flags` seeds the durable launch flags;
    /// `stored` is what the state file holds before launch; `unreadable`
    /// makes the state file exist but fail to read (a prewarm before first
    /// unlock). `inactive` is a server saved beside `stored` before several
    /// could sync at once. `after` launches again over the same state.
    private func makeModel(
        flags: [String: Bool] = [:],
        stored: SyncConfiguration? = nil,
        inactive: SyncConfiguration? = nil,
        progress: Bool = false,
        after previousLaunch: Harness? = nil,
        unreadable: Bool = false,
        access: FakeHealthAccess = FakeHealthAccess(),
        pro: Bool = true,
        subscriptions: SubscriptionStore? = nil,
        sender: FakeCopySender? = nil,
        capabilities: any ServerCapabilitiesReading = NoCapabilities(),
        reminders: RecordingReminderCenter = RecordingReminderCenter()
    ) async throws -> Harness {
        let dir = previousLaunch?.directory ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("puls-appmodel-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tokens = previousLaunch?.tokens ?? InMemoryTokenStore(token: inactive == nil ? stored?.authToken : nil)
        if let inactive, let stored {
            let previous = HealthSyncEngine(
                store: SyncStateStore(directory: dir, tokenStore: tokens),
                eventLog: SyncEventLog(directory: dir), wakeLog: WakeLog(directory: dir))
            let saved = await previous.configure(inactive)
            XCTAssertTrue(saved)
            await previous.store.update(steps) { $0.totalSamplesExported = 3 }
            let switched = await previous.configure(stored, confirmServerIdentity: true)
            XCTAssertTrue(switched)
            await previous.store.update(steps) { $0.totalSamplesExported = 10 }
            await previous.store.persistNow()
        } else if unreadable {
            // A directory where the file should be: exists, cannot be read.
            try FileManager.default.createDirectory(
                at: dir.appendingPathComponent("sync-state.json"), withIntermediateDirectories: true)
        } else if stored != nil || progress {
            let previous = SyncStateStore(directory: dir, tokenStore: tokens)
            if let stored { await previous.setConfiguration(stored) }
            if progress {
                await previous.update(steps) { $0.totalSamplesExported = 10 }
            }
            await previous.persistNow()
        }
        let engine = HealthSyncEngine(
            store: SyncStateStore(directory: dir, tokenStore: tokens),
            eventLog: SyncEventLog(directory: dir),
            wakeLog: WakeLog(directory: dir))
        let suite = "AppModelTests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        for (key, value) in flags { defaults.set(value, forKey: key) }
        let model = AppModel(
            engine: engine,
            scheduler: BackgroundSyncScheduler(
                engine: engine,
                catchupTaskIdentifier: "org.example.appmodeltests.catchup",
                refreshTaskIdentifier: "org.example.appmodeltests.refresh",
                backfillTaskIdentifier: "org.example.appmodeltests.backfill"),
            storage: ServerStorage(directory: dir.appendingPathComponent("servers", isDirectory: true), tokenStore: tokens),
            defaults: defaults,
            healthAccess: access,
            capabilitiesReader: capabilities,
            subscriptions: subscriptions ?? SubscriptionStore(entitlementReader: { pro }, productReader: { [] }),
            oneTime: OneTimeModel(
                history: SentCopies(directory: dir.appendingPathComponent("copies", isDirectory: true)),
                makeSender: { _, _, dates in
                    let sender = sender ?? FakeCopySender()
                    sender.dates.withLock { $0.append(dates) }
                    return sender
                }),
            reminders: ReminderModel(center: reminders, defaults: defaults))
        cleanups.append {
            await engine.stopObserving()
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: dir)
        }
        return Harness(
            model: model, engine: engine, defaults: defaults, access: access, directory: dir, tokens: tokens)
    }

    /// Adds a server the way the Connections tab does, first Apply included.
    @discardableResult
    private func add(
        _ url: URL, token: String, user: String? = nil, types: Set<String> = [], to model: AppModel
    ) async -> ServerModel {
        var setup = DatabaseSetup(applied: SyncConfiguration(), preferred: .own)
        setup.receivePairing(PairingPayload(serverURL: url, token: token, userID: user ?? self.user))
        let problem = await model.connect(setup)
        XCTAssertNil(problem)
        let server = model.server
        XCTAssertTrue(server.isSettingUpInitialSync)
        server.config.enabledTypes = types
        let applied = await server.applyDatabaseConfiguration()
        XCTAssertTrue(applied)
        let settled = await eventually { !server.isSyncingAll }
        XCTAssertTrue(settled)
        return server
    }

    /// A changed user ID is one more connection. The one that was edited goes on
    /// as it did, with its progress.
    func testAChangedUserBecomesAConnectionOfItsOwn() async throws {
        let h = try await makeModel(
            flags: ["onboardingCompleted": true],
            stored: SyncConfiguration(enabledTypes: [steps], serverURL: mine, authToken: "own", userID: user), progress: true)
        await h.model.start()
        let first = h.model.server
        let original = first.appliedConfig
        h.model.config.userID = otherUser
        let applied = await h.model.applyConfiguration()
        XCTAssertFalse(applied)
        XCTAssertNotNil(h.model.pendingServerChange)
        XCTAssertEqual(h.model.config.userID, otherUser, "the draft waits for the answer")

        h.model.confirmServerChange()
        let added = await eventually { h.model.server !== first }
        XCTAssertTrue(added)
        XCTAssertNil(h.model.pendingServerChange)
        XCTAssertEqual(h.model.connections.count, 2)
        XCTAssertEqual(first.appliedConfig, original)
        XCTAssertEqual(first.config, original)
        XCTAssertEqual(h.model.appliedConfig.userID, otherUser)
        XCTAssertEqual(h.model.appliedConfig.serverURL, mine)
        XCTAssertEqual(h.model.appliedConfig.enabledTypes, [steps])
        let kept = await first.engine.store.state(for: steps)
        XCTAssertEqual(kept.totalSamplesExported, 10)
        let fresh = await h.model.server.engine.store.state(for: steps)
        XCTAssertEqual(fresh.totalSamplesExported, 0)
        let settled = await eventually { !h.model.isSyncingAll }
        XCTAssertTrue(settled)
    }

    func testConnectionNamesAreLocalAndSettingsRenderWithoutLegacySetupChoices() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: SyncConfiguration(enabledTypes: [steps], serverURL: mine))
        await h.model.start()
        let server = h.model.server
        let configuration = h.model.appliedConfig
        XCTAssertEqual(server.name, "mine.example.test")
        let renamed = await server.rename("Personal archive")
        XCTAssertTrue(renamed)
        XCTAssertEqual(server.name, "Personal archive")
        XCTAssertEqual(h.model.appliedConfig, configuration)
        XCTAssertEqual(h.model.config, configuration)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        for (label, view) in [
            ("Named connection", AnyView(NavigationStack { SyncView(path: .constant([])) }.environment(h.model))),
            ("Connection settings", AnyView(NavigationStack { ConnectionSettingsView() }.environment(h.model)))
        ] {
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            let controller = UIHostingController(rootView: view)
            window.rootViewController = controller; window.makeKeyAndVisible()
            controller.view.frame = window.bounds; window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(200))
            let attachment = XCTAttachment(image: UIGraphicsImageRenderer(size: window.bounds.size).image { _ in
                controller.view.drawHierarchy(in: controller.view.bounds, afterScreenUpdates: true)
            })
            attachment.name = label; attachment.lifetime = .keepAlways; add(attachment)
            window.isHidden = true
        }
        let cleared = await server.rename("")
        XCTAssertTrue(cleared)
        XCTAssertEqual(server.name, "mine.example.test")
    }

    func testTypeSyncSheetDraftIsLocalAndStagesAtomically() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: SyncConfiguration(enabledTypes: [steps], serverURL: mine))
        await h.model.start()
        let original = h.model.config
        var sheet = TypeSyncDraft(identifier: heartRate, configuration: original)
        sheet.raw = false
        sheet.includesAggregates = true
        sheet.aggregates = [try XCTUnwrap(AggregateConfig.dailyDefault(for: heartRate)).with(interval: (1, .hour), deviceFilter: .watch)]
        XCTAssertEqual(h.model.config, original, "editing or cancelling the sheet must not change the shared draft")
        XCTAssertTrue(h.model.stageTypeSync(sheet))
        XCTAssertEqual(h.model.config.enabledTypes, [steps])
        XCTAssertEqual(h.model.config.aggregates, sheet.aggregates)
        XCTAssertEqual(h.model.appliedConfig, original, "staging never applies or uploads")
        let stored = await h.engine.store.configuration
        XCTAssertEqual(stored, original)
    }

    func testUndoOneTypeKeepsOtherPendingChangesAndExistingSeriesOptions() async throws {
        var old = AggregateConfig(typeIdentifier: heartRate, function: .average, intervalValue: 5, intervalUnit: .minute, deviceFilter: .watch)
        old.startDate = Date(timeIntervalSince1970: 1_600_000_000)
        old.settleDelay = 900
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: SyncConfiguration(enabledTypes: [steps], serverURL: mine, aggregates: [old]))
        await h.model.start()
        h.model.config.batchSize = 500
        var sheet = TypeSyncDraft(identifier: heartRate, configuration: h.model.config)
        XCTAssertEqual(sheet.aggregates, [old])
        sheet.raw = true
        sheet.aggregates.append(try XCTUnwrap(AggregateConfig.dailyDefault(for: heartRate)))
        XCTAssertTrue(h.model.stageTypeSync(sheet))
        h.model.setSyncRawTypes(h.model.config.enabledTypes.union(["HKQuantityTypeIdentifierBodyMass"]))
        h.model.discardTypeSyncChanges(heartRate)
        XCTAssertEqual(h.model.config.aggregates, [old])
        XCTAssertFalse(h.model.config.enabledTypes.contains(heartRate))
        XCTAssertTrue(h.model.config.enabledTypes.contains("HKQuantityTypeIdentifierBodyMass"))
        XCTAssertEqual(h.model.config.batchSize, 500)
        h.model.discardChanges()
        XCTAssertEqual(h.model.config, h.model.appliedConfig)
    }

    func testUndoTypeRestoresAggregateOrderingWithoutPhantomChanges() async throws {
        let a = try XCTUnwrap(AggregateConfig.dailyDefault(for: heartRate))
        let b = try XCTUnwrap(AggregateConfig.dailyDefault(for: steps))
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: SyncConfiguration(serverURL: mine, aggregates: [a, b]))
        await h.model.start()
        var sheet = TypeSyncDraft(identifier: heartRate, configuration: h.model.config)
        sheet.aggregates = [a.with(interval: (1, .hour))]
        XCTAssertTrue(h.model.stageTypeSync(sheet))
        h.model.discardTypeSyncChanges(heartRate)
        XCTAssertEqual(h.model.config.aggregates, [a, b])
        XCTAssertFalse(h.model.hasPendingChanges)
    }

    func testUndoAggregateChangesPreservesRawDraftAndAggregateOrder() async throws {
        let a = try XCTUnwrap(AggregateConfig.dailyDefault(for: heartRate))
        let b = try XCTUnwrap(AggregateConfig.dailyDefault(for: steps))
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: SyncConfiguration(serverURL: mine, aggregates: [a, b]))
        await h.model.start()
        h.model.config.enabledTypes.insert(heartRate)
        h.model.config.aggregates[0] = a.with(interval: (1, .hour))
        h.model.discardTypeAggregateChanges(heartRate)
        XCTAssertEqual(h.model.config.aggregates, [a, b])
        XCTAssertTrue(h.model.config.enabledTypes.contains(heartRate))
        h.model.config.enabledTypes.remove(heartRate)
        XCTAssertFalse(h.model.hasPendingChanges)
    }

    func testTypeSyncFreeLimitRejectsWholeAddition() async throws {
        let chosen = Set(HealthTypeCatalog.all.prefix(5).map(\.identifier))
        let id = try XCTUnwrap(HealthTypeCatalog.all.first { !chosen.contains($0.identifier) }).identifier
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: SyncConfiguration(enabledTypes: chosen, serverURL: mine), pro: false)
        await h.model.start()
        let original = h.model.config
        let sheet = TypeSyncDraft(identifier: id, configuration: original)
        XCTAssertFalse(h.model.stageTypeSync(sheet))
        XCTAssertEqual(h.model.config, original)
        XCTAssertTrue(h.model.showsPro)
    }

    func testExportStartsEmptyEvenWithConfiguredRawAndAggregateSync() async throws {
        let aggregate = try XCTUnwrap(AggregateConfig.dailyDefault(for: heartRate))
        let saved = SyncConfiguration(enabledTypes: [steps], serverURL: mine, aggregates: [aggregate])
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: saved)
        XCTAssertTrue(h.model.exportSelection.isEmpty)
        await h.model.start()
        XCTAssertTrue(h.model.exportSelection.isEmpty)
        XCTAssertEqual(h.model.export.draft.selectedTypeCount, 0)
        XCTAssertEqual(h.model.appliedConfig.enabledTypes, [steps])
        XCTAssertEqual(h.model.appliedConfig.aggregates, [aggregate])
        h.model.startExport()
        XCTAssertFalse(h.model.export.isRunning)
    }

    func testLoadingSyncNeverAddsToAnEarlyExplicitExportSelection() async throws {
        let aggregate = try XCTUnwrap(AggregateConfig.dailyDefault(for: heartRate))
        let saved = SyncConfiguration(enabledTypes: [steps], serverURL: mine, aggregates: [aggregate])
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: saved)
        h.model.export.include(type: heartRate)
        await h.model.start()
        XCTAssertEqual(h.model.export.draft.types, [heartRate])
        XCTAssertTrue(h.model.export.draft.aggregates.isEmpty)
        XCTAssertFalse(h.model.export.isRunning)
    }

    func testExportTypeAdditionsAndClearNeverChangeSyncOrStartAnExport() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: SyncConfiguration(enabledTypes: [steps], serverURL: mine))
        await h.model.start()
        let sync = h.model.config
        h.model.export.draft.types = [steps]
        h.model.export.include(type: heartRate)
        h.model.export.include(type: heartRate)
        h.model.export.draft.aggregates = [try XCTUnwrap(AggregateConfig.dailyDefault(for: heartRate))]
        XCTAssertEqual(h.model.export.draft.types, [steps, heartRate])
        XCTAssertEqual(h.model.export.draft.selectedTypeCount, 2)
        XCTAssertFalse(h.model.export.isRunning)
        let actions = TypeActions()
        actions.addedToExport("Heart Rate", count: 2)
        actions.notice = nil
        XCTAssertEqual(h.model.export.draft.types, [steps, heartRate], "dismissal is not removal")
        h.model.export.clearSelection()
        XCTAssertTrue(h.model.exportSelection.isEmpty)
        XCTAssertEqual(h.model.config, sync)
        XCTAssertEqual(h.model.appliedConfig, sync)
    }

    /// The export has an engine of its own, so it does not wait for the history.
    func testExportStartsWhileHistoryIsBeingSent() async throws {
        let h = try await makeModel(
            flags: ["onboardingCompleted": true],
            stored: SyncConfiguration(enabledTypes: [steps], serverURL: mine, authToken: "own", userID: user), progress: true)
        await h.model.start()
        await h.access.holdNextSync()
        h.model.config.enabledTypes.insert(heartRate)
        let applied = await h.model.applyConfiguration(syncNewTypes: true)
        XCTAssertTrue(applied)
        let sending = await eventually { await h.access.syncedTypes.contains(heartRate) }
        XCTAssertTrue(sending)
        XCTAssertTrue(h.model.isSyncingAll)

        // Held at its own question, so it is still running when looked at.
        await h.access.pauseNextRequest()
        h.model.export.draft.types = ["HKQuantityTypeIdentifierBodyMass"]
        h.model.startExport()
        let asking = await eventually { await h.access.hasPausedRequest }
        XCTAssertTrue(asking)
        XCTAssertTrue(h.model.export.isRunning)
        XCTAssertTrue(h.model.isSyncingAll, "and the history goes on")

        h.model.export.cancel()
        await h.access.resumeRequest()
        let stopped = await eventually { !h.model.export.isRunning }
        XCTAssertTrue(stopped)
        await h.access.releaseSync()
        let settled = await eventually { !h.model.isSyncingAll }
        XCTAssertTrue(settled)
    }

    func testActiveExportRejectsDraftChangesAndCancelsCleanly() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        h.model.export.draft.types = [steps]
        let before = h.model.export.draft
        h.model.export.start(configuration: h.model.appliedConfig, engine: h.engine) {
            try? await Task.sleep(for: .seconds(10))
        }
        h.model.export.include(type: heartRate)
        h.model.export.clearSelection()
        XCTAssertEqual(h.model.export.draft, before)
        h.model.export.cancel()
        let stopped = await eventually { !h.model.export.isRunning }
        XCTAssertTrue(stopped)
        XCTAssertEqual(h.model.export.notice, .cancelled)
    }

    func testSyncReviewDescribesOtherSettingsWithoutCredentials() {
        let old = SyncConfiguration(authToken: "old-private-test-token")
        var new = old
        new.authToken = "new-private-test-token"
        new.batchSize = 500
        new.includeWorkoutRoutes = !old.includeWorkoutRoutes
        let copy = SyncSettingsChanges(from: old, to: new).lines.joined(separator: " ")
        XCTAssertTrue(copy.contains("Batch size"))
        XCTAssertTrue(copy.contains("Workout route"))
        XCTAssertTrue(copy.contains("credentials updated"))
        XCTAssertFalse(copy.contains("private-test-token"))
    }

    func testTypeActionsVisualsAndLocalCancellationAtLargeText() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: SyncConfiguration(enabledTypes: [steps], serverURL: mine))
        await h.model.start()
        let config = h.model.config
        h.model.config.aggregates = [try XCTUnwrap(AggregateConfig.dailyDefault(for: heartRate))]
        let descriptor = try XCTUnwrap(HealthTypeCatalog.descriptor(for: heartRate))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let actions = TypeActions()
        for size in [DynamicTypeSize.large, .accessibility3] {
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
            let controller = UIHostingController(rootView: TypeDataSelectionSheet(descriptor: descriptor, configuration: h.model.config)
                .environment(h.model).environment(actions).dynamicTypeSize(size).preferredColorScheme(.dark))
            window.rootViewController = controller
            window.makeKeyAndVisible()
            controller.view.frame = window.bounds
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(200))
            let image = UIGraphicsImageRenderer(size: window.bounds.size).image { controller.view.layer.render(in: $0.cgContext) }
            let attachment = XCTAttachment(image: image)
            attachment.name = "Type sync choices \(size)"
            attachment.lifetime = .keepAlways
            add(attachment)
            window.isHidden = true
        }
        XCTAssertEqual(h.model.appliedConfig, config)
        XCTAssertFalse(h.model.config.enabledTypes.contains(heartRate))
    }

    func testConnectionsCardsAndRemovalModalRenderOnPhone() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: SyncConfiguration(enabledTypes: [steps], serverURL: mine))
        await h.model.start()
        let shared = await add(second, token: "second", types: [heartRate], to: h.model)
        await shared.pause()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let size = CGSize(width: 393, height: 852)
        let views: [(String, AnyView)] = [
            ("Connections cards", AnyView(NavigationStack { ConnectionsView(path: .constant([])) }.environment(h.model))),
            ("Removal full screen", AnyView(ConnectionRemovalView(server: shared, remove: { false }).environment(h.model)))
        ]
        for (name, view) in views {
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: size)
            let controller = UIHostingController(rootView: view)
            window.rootViewController = controller; window.makeKeyAndVisible(); controller.view.frame = window.bounds
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
            let attachment = XCTAttachment(image: UIGraphicsImageRenderer(size: size).image { _ in
                controller.view.drawHierarchy(in: controller.view.bounds, afterScreenUpdates: true)
            })
            attachment.name = name; attachment.lifetime = .keepAlways; add(attachment)
            window.isHidden = true
        }
        XCTAssertEqual(h.model.connections.count, 2, "Rendering removal must not unpair or upload anything")
    }
    func testConnectedTypeFlowScreenshots() async throws {
        let defaults = UserDefaults.standard
        let keys = ["PulsInitialType", "PulsInitialTab", "PulsFixtureProfiles"]
        let old = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, old) { defaults.set(value, forKey: key) } }
        defaults.set(heartRate, forKey: "PulsInitialType")
        defaults.set(true, forKey: "PulsFixtureProfiles")
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: SyncConfiguration(enabledTypes: [steps], serverURL: mine))
        await h.model.start()
        h.model.export.include(type: heartRate)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        for tab in ["explore", "export", "sync"] {
            defaults.set(tab, forKey: "PulsInitialTab")
            let actions = TypeActions()
            if tab == "explore" { actions.addedToExport("Heart Rate", count: h.model.export.draft.selectedTypeCount) }
            if tab == "sync" {
                h.model.config.aggregates = [try XCTUnwrap(AggregateConfig.dailyDefault(for: heartRate))]
            }
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
            let controller = UIHostingController(rootView: RootView(typeActions: actions).environment(h.model).preferredColorScheme(.dark))
            window.rootViewController = controller
            window.makeKeyAndVisible()
            controller.view.frame = window.bounds
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(400))
            let attachment = XCTAttachment(image: UIGraphicsImageRenderer(size: window.bounds.size).image {
                controller.view.layer.render(in: $0.cgContext)
            })
            attachment.name = "Connected type flow \(tab)"
            attachment.lifetime = .keepAlways
            add(attachment)
            window.isHidden = true
        }
    }

    /// The paywall with the StoreKit fixture's products, at the default size
    /// and an accessibility size. Set TEST_RUNNER_PULS_RENDER_DIR to also
    /// write the PNGs to a host folder for design review.
    func testPaywallRendersWithProductsOnPhoneAndAtLargeText() async throws {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        if os.majorVersion == 26 && os.minorVersion == 5 {
            throw XCTSkip("iOS 26.5 StoreKitTest regression FB22237318; see SubscriptionStoreTests")
        }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Pro", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        let subscriptions = SubscriptionStore(entitlementReader: { false })
        defer { subscriptions.stop() }
        await subscriptions.refreshEntitlements()
        await subscriptions.loadProducts()
        XCTAssertEqual(subscriptions.products.count, 3)
        XCTAssertFalse(subscriptions.hasPro)
        let h = try await makeModel(subscriptions: subscriptions)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let renderDir = ProcessInfo.processInfo.environment["PULS_RENDER_DIR"].map { URL(fileURLWithPath: $0) }
        for (textSize, height) in [(DynamicTypeSize.large, 852.0), (.accessibility3, 2400.0)] {
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 393, height: height)
            let controller = UIHostingController(rootView:
                NavigationStack { ProView() }.environment(h.model).dynamicTypeSize(textSize))
            window.rootViewController = controller
            window.makeKeyAndVisible()
            controller.view.frame = window.bounds
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(500))
            let image = UIGraphicsImageRenderer(size: window.bounds.size).image { _ in
                controller.view.drawHierarchy(in: controller.view.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = "Paywall \(textSize)"
            attachment.lifetime = .keepAlways
            add(attachment)
            if let renderDir, let png = image.pngData() {
                try FileManager.default.createDirectory(at: renderDir, withIntermediateDirectories: true)
                try png.write(to: renderDir.appendingPathComponent("paywall-\(textSize).png"))
            }
            window.isHidden = true
        }
    }

    func testComplimentaryPlanRendersOnPhoneAndAtLargeText() async throws {
        let gift = EarlyUserProGift(storage: InMemoryTokenStore(), eligibilityReader: { true })
        let subscriptions = SubscriptionStore(entitlementReader: { false }, earlyUserGift: gift, productReader: { [] })
        await subscriptions.beginForegroundVisit()
        defer { subscriptions.stop() }
        let h = try await makeModel(subscriptions: subscriptions)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        for textSize in [DynamicTypeSize.large, .accessibility3] {
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            let controller = UIHostingController(rootView:
                NavigationStack { ProView() }.environment(h.model).dynamicTypeSize(textSize))
            window.rootViewController = controller
            window.makeKeyAndVisible()
            controller.view.frame = window.bounds
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(200))
            let image = UIGraphicsImageRenderer(size: window.bounds.size).image { context in
                controller.view.layer.render(in: context.cgContext)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = "Complimentary Pro \(textSize)"
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTAssertTrue(subscriptions.hasPro)
            XCTAssertNotNil(subscriptions.complimentaryExpiresAt)
            XCTAssertNil(subscriptions.plan, "A gift must not invent a subscription")
            window.isHidden = true
        }
    }

    func testGiftWelcomeScreenshots() async throws {
        let gift = EarlyUserProGift(storage: InMemoryTokenStore(), eligibilityReader: { true })
        let subscriptions = SubscriptionStore(entitlementReader: { false }, earlyUserGift: gift, productReader: { [] })
        await subscriptions.beginForegroundVisit()
        defer { subscriptions.stop() }
        let h = try await makeModel(flags: ["onboardingCompleted": true], subscriptions: subscriptions)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        let controller = UIHostingController(rootView: RootView().environment(h.model))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.frame = window.bounds
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertTrue(subscriptions.showsGiftWelcome)
        XCTAssertFalse(h.model.showsOnboarding)
        func capture(_ name: String) {
            let image = UIGraphicsImageRenderer(size: window.bounds.size).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        capture("gift_welcome_first_open")
        subscriptions.dismissGiftWelcome()
        h.model.showPro()
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertTrue(h.model.showsPro)
        XCTAssertFalse(subscriptions.showsGiftWelcome)
        capture("gift_plan_after_view_gift")
        window.isHidden = true
    }

    func testFreeHistoricalExportPromptsBeforeHealthAccess() async throws {
        let harness = try await makeModel(pro: false)
        await harness.model.start()
        harness.model.export.include(type: steps)
        harness.model.export.draft.range = .allTime
        harness.model.startExport()
        let prompted = await eventually { harness.model.showsPro }
        XCTAssertTrue(prompted)
        XCTAssertEqual(harness.model.proContext, .exportHistory)
        XCTAssertEqual(harness.model.export.draft.range, .allTime, "Upgrade prompt must preserve the export draft")
        XCTAssertFalse(harness.model.export.isRunning)
        let requests = await harness.access.requests
        XCTAssertTrue(requests.isEmpty)
    }

    func testHistoricalSyncDateIsKeptAsUnappliedUpgradeDraft() async throws {
        let harness = try await makeModel(pro: false)
        await harness.model.start()
        let appliedStart = harness.model.appliedConfig.startDate
        let requested = Date().addingTimeInterval(-180 * 86_400)
        harness.model.setSyncStartDate(requested)
        XCTAssertEqual(harness.model.proContext, .syncHistory)
        XCTAssertTrue(harness.model.showsPro)
        XCTAssertEqual(harness.model.config.startDate, requested)
        XCTAssertEqual(harness.model.appliedConfig.startDate, appliedStart)
        XCTAssertTrue(harness.model.hasPendingSettingsChanges)
        let requests = await harness.access.requests
        XCTAssertTrue(requests.isEmpty)
    }

    func testFreeSixTypeSelectionDoesNotApplyOrRequestHealthAccess() async throws {
        let harness = try await makeModel(pro: false)
        await harness.model.start()
        harness.model.config.serverURL = mine
        harness.model.config.enabledTypes = Set(HealthTypeCatalog.all.prefix(6).map(\.identifier))
        XCTAssertEqual(harness.model.config.enabledTypes.count, 6)
        let applied = await harness.model.applyConfiguration()
        XCTAssertFalse(applied)
        XCTAssertTrue(harness.model.showsPro)
        XCTAssertEqual(harness.model.proContext, .syncTypes)
        XCTAssertEqual(harness.model.config.enabledTypes.count, 6, "Upgrade prompt must preserve the sync draft")
        XCTAssertNil(harness.model.appliedConfig.serverURL)
        let requests = await harness.access.requests
        XCTAssertTrue(requests.isEmpty)
    }

    /// Polls until `condition` holds; bounded by iterations so a broken build
    /// fails rather than hangs.
    private func eventually(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<6_000 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }

    private func pairingLink(host: String) -> URL {
        URL(string: "puls://pair?url=https://\(host)&token=t-\(host)&user=\(user)")!
    }

    private func payload(host: String) -> PairingPayload {
        PairingPayload(serverURL: URL(string: "https://\(host)")!, token: "t-\(host)", userID: user)
    }

    // MARK: - Whether the first-run flow shows

    /// Decided in `init`, before anything is read, from the two durable flags.
    func testInitDecidesFromTheDurableFlagsAlone() async throws {
        let fresh = try await makeModel()
        XCTAssertTrue(fresh.model.showsOnboarding, "a fresh install opens straight into the flow")

        let finished = try await makeModel(flags: ["onboardingCompleted": true])
        XCTAssertFalse(finished.model.showsOnboarding)

        // Any install that has been through Apply, the flow's own included.
        let applied = try await makeModel(flags: ["authorizationRequested": true])
        XCTAssertFalse(applied.model.showsOnboarding)
        await applied.model.start()
        XCTAssertFalse(applied.model.showsOnboarding, "a prior Apply never sees the flow")
    }

    /// `startBody` corrects `init`'s guess from the stored configuration: an
    /// install with a database or with types is configured, whatever its
    /// flags say (an upgrade from before the flow, a lost UserDefaults).
    func testStartCorrectsTheGuessForAConfiguredInstall() async throws {
        let withDatabase = try await makeModel(stored: SyncConfiguration(serverURL: mine, authToken: "own"))
        XCTAssertTrue(withDatabase.model.showsOnboarding, "init cannot know yet")
        await withDatabase.model.start()
        XCTAssertFalse(withDatabase.model.showsOnboarding)
        XCTAssertTrue(withDatabase.defaults.bool(forKey: "onboardingCompleted"), "and it stays down")

        let withTypes = try await makeModel(stored: SyncConfiguration(enabledTypes: [steps]))
        await withTypes.model.start()
        XCTAssertFalse(withTypes.model.showsOnboarding)
        XCTAssertTrue(withTypes.defaults.bool(forKey: "onboardingCompleted"))
    }

    /// A fresh install keeps the flow, with the starter set in the draft —
    /// the draft only: nothing reaches the engine before the last page.
    func testAFreshInstallKeepsTheFlowWithTheStarterSetStagedOnly() async throws {
        let h = try await makeModel()
        await h.model.start()

        XCTAssertTrue(h.model.showsOnboarding)
        XCTAssertEqual(h.model.config.enabledTypes, TypePresets.common)
        let applied = await h.engine.store.configuration
        XCTAssertTrue(applied.enabledTypes.isEmpty, "preselected, not applied")
        XCTAssertTrue(h.model.appliedConfig.enabledTypes.isEmpty)
        XCTAssertFalse(h.defaults.bool(forKey: "onboardingCompleted"))
    }

    /// A state file that exists but cannot be read hides a real setup behind
    /// an empty one: the flow stays down without recording that it ran, and
    /// Apply is refused rather than taking a setup that would vanish.
    func testAnUnreadableStateFileKeepsTheFlowDownAndRefusesApply() async throws {
        let h = try await makeModel(unreadable: true)
        XCTAssertTrue(h.model.showsOnboarding)
        await h.model.start()

        XCTAssertTrue(h.model.stateFileUnreadable)
        XCTAssertFalse(h.model.showsOnboarding)
        XCTAssertFalse(h.defaults.bool(forKey: "onboardingCompleted"), "this launch cannot know")

        h.model.config.enabledTypes = [steps]
        let applied = await h.model.applyConfiguration(syncNewTypes: true)
        XCTAssertFalse(applied)
        XCTAssertNotNil(h.model.lastErrorMessage)
        XCTAssertTrue(h.model.appliedConfig.enabledTypes.isEmpty)
        let requests = await h.access.requests
        XCTAssertTrue(requests.isEmpty, "a refused Apply asks iOS nothing")
    }

    // MARK: - The Health page (App Review 5.1.1(iv))

    func testHealthIsLastAfterExportAndSyncContext() {
        let expected: [OnboardingView.Page] = [.welcome, .export, .sync, .health]
        XCTAssertEqual(OnboardingView.pages(healthSettled: false), expected)
        XCTAssertEqual(OnboardingView.pages(healthSettled: true), expected)
    }

    func testFreeTypeSelectionCountsOverlapAndRejectsOnlyNewTypes() async throws {
        let h = try await makeModel(pro: false)
        await h.model.subscriptions.refreshEntitlements()
        let types = Set(HealthTypeCatalog.all.prefix(5).map(\.identifier))
        h.model.config.enabledTypes = types
        let extra = try XCTUnwrap(HealthTypeCatalog.all.first { !types.contains($0.identifier) }?.identifier)
        h.model.setSyncRawTypes(types.union([extra]))
        XCTAssertEqual(h.model.config.enabledTypes, types)
        XCTAssertTrue(h.model.showsPro)
        XCTAssertEqual(h.model.proContext, .syncTypes)
        XCTAssertTrue(h.model.syncTypeRequiresPro(extra))

        let shared = try XCTUnwrap(AggregateList.measurementTypes.first { types.contains($0.identifier) }?.identifier)
        h.model.editAggregates(.sync) { $0.addType(shared) }
        XCTAssertEqual(h.model.config.observedTypeIdentifiers, types)
        XCTAssertFalse(h.model.syncTypeRequiresPro(shared))
        h.model.setSyncRawTypes([shared])
        XCTAssertEqual(h.model.config.enabledTypes, [shared])
        XCTAssertFalse(h.model.syncTypeRequiresPro(extra))
    }

    func testExistingOverLimitFreeSelectionIsPausedAndExplained() async throws {
        var saved = SyncConfiguration()
        saved.serverURL = mine
        saved.enabledTypes = Set(HealthTypeCatalog.all.prefix(6).map(\.identifier))
        let h = try await makeModel(stored: saved, pro: false)
        await h.model.start()
        XCTAssertTrue(h.model.syncPausedByPlan)
        XCTAssertTrue(h.model.syncPlanNotice?.contains("6 health data types") == true)
        await h.model.syncNow(trigger: "manual")
        XCTAssertTrue(h.model.showsPro)
        XCTAssertFalse(h.model.isSyncingAll)
        XCTAssertEqual(h.model.appliedConfig.enabledTypes, saved.enabledTypes)
        let synced = await h.access.syncedTypes
        XCTAssertTrue(synced.isEmpty)
    }

    func testFreeExportRangePromptsWithoutChangingSelection() async throws {
        let h = try await makeModel(pro: false)
        await h.model.subscriptions.refreshEntitlements()
        h.model.export.draft.range = .last30Days
        h.model.checkExportRangeAccess()
        XCTAssertFalse(h.model.showsPro)
        h.model.export.draft.range = .lastYear
        h.model.checkExportRangeAccess()
        XCTAssertTrue(h.model.showsPro)
        XCTAssertEqual(h.model.export.draft.range, .lastYear)
        h.model.showsPro = false
        h.model.export.draft.customRange = true
        h.model.export.draft.customDays = 30
        h.model.checkExportRangeAccess()
        XCTAssertFalse(h.model.showsPro)
        h.model.export.draft.customDays = 31
        h.model.checkExportRangeAccess()
        XCTAssertTrue(h.model.showsPro)
        h.model.showsPro = false
        h.model.export.draft.countsDays = false
        h.model.export.draft.customStart = Calendar.current.date(byAdding: .day, value: -31, to: Date())!
        h.model.checkExportRangeAccess()
        XCTAssertTrue(h.model.showsPro)
    }

    /// Asked before `start()` has run — the flow's `.task` can be first — the
    /// answer still waits for the stored state and the preselected starter
    /// set; an empty draft would read as nothing to ask and open pages 3–4.
    func testHealthAccessPendingWaitsForTheStarterSet() async throws {
        let h = try await makeModel()
        let pending = await h.model.onboardingHealthAccessPending()
        XCTAssertTrue(pending)
        XCTAssertEqual(h.model.config.enabledTypes, TypePresets.common)
    }

    /// Continue asks iOS for the draft's types, applies nothing, and once
    /// answered the page is settled.
    func testAnsweringTheSheetSettlesThePageWithoutApplying() async throws {
        let h = try await makeModel()
        await h.model.start()
        let before = await h.model.onboardingHealthAccessPending()
        XCTAssertTrue(before)

        await h.model.requestOnboardingHealthAccess()

        let requests = await h.access.requests
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(Set(requests.first ?? []), ExportSelection(configuration: h.model.config).readAuthorizationIdentifiers)
        let after = await h.model.onboardingHealthAccessPending()
        XCTAssertFalse(after)
        XCTAssertTrue(h.model.showsOnboarding)
        let applied = await h.engine.store.configuration
        XCTAssertTrue(applied.enabledTypes.isEmpty, "the Health page applies nothing")
    }

    func testEnhancedWorkoutPermissionsFollowEachSelection() async throws {
        let workout = HealthTypeCatalog.workoutIdentifier
        let h = try await makeModel()
        await h.model.start()
        h.model.config.enabledTypes = [workout]
        h.model.config.aggregates = []
        h.model.config.includeWorkoutEnhancedData = false
        await h.model.requestAccessForEnabledTypesIfNeeded()
        let basic = await h.access.determined
        XCTAssertEqual(basic, [workout])

        let export = ExportSelection(types: [workout], includeWorkoutEnhancedData: true)
        await h.model.requestHealthAccessForExport(selection: export)
        let exportReads = await h.access.determined
        XCTAssertTrue(exportReads.contains(heartRate))
        XCTAssertTrue(exportReads.contains("HKQuantityTypeIdentifierRunningPower"))
        XCTAssertEqual(h.model.config.observedTypeIdentifiers, [workout])

        let sync = try await makeModel()
        await sync.model.start()
        sync.model.config.enabledTypes = [workout]
        sync.model.config.aggregates = []
        sync.model.config.includeWorkoutEnhancedData = true
        await sync.model.requestAccessForEnabledTypesIfNeeded()
        let syncReads = await sync.access.determined
        XCTAssertEqual(syncReads, exportReads)
        XCTAssertEqual(sync.model.config.observedTypeIdentifiers, [workout])
        XCTAssertTrue(ExportSelection(types: [], includeWorkoutEnhancedData: true)
            .readAuthorizationIdentifiers.isEmpty)
    }

    /// Routes are asked for when an export, a request or an invitation names
    /// them, whatever the person's own server syncs, and never otherwise.
    func testWorkoutRoutesAreAskedForOnlyWhenTheSelectionHasThem() async throws {
        let workout = HealthTypeCatalog.workoutIdentifier
        let h = try await makeModel()
        await h.model.start()
        XCTAssertTrue(h.model.config.includeWorkoutRoutes, "a server's own default")

        let plain = ExportSelection(types: [workout])
        await h.model.requestHealthAccessForExport(selection: plain)
        await h.model.requestHealthAccessForExport(selection: plain)
        let first = await h.access.routeAnswers
        XCTAssertEqual(first, [false])

        // Workouts are answered by now; the routes still need their question.
        let routes = ExportSelection(types: [workout], includeWorkoutRoutes: true)
        await h.model.requestHealthAccessForExport(selection: routes)
        await h.model.requestHealthAccessForExport(selection: routes)
        let both = await h.access.routeAnswers
        XCTAssertEqual(both, [false, true])

        let sync = try await makeModel()
        await sync.model.start()
        sync.model.config.enabledTypes = [workout]
        await sync.model.requestAccessForEnabledTypesIfNeeded()
        let own = await sync.access.routeAnswers
        XCTAssertEqual(own, [nil], "a server's own setting decides for its sync")
    }

    /// Any answer moves on: iOS 27's Don't Allow on the history page leaves
    /// the types undetermined, but the person has answered.
    func testDontAllowOnTheHistoryPageAlsoSettlesThePage() async throws {
        let access = FakeHealthAccess()
        await access.set(answer: .declined)
        let h = try await makeModel(access: access)
        await h.model.start()

        await h.model.requestOnboardingHealthAccess()

        let pending = await h.model.onboardingHealthAccessPending()
        XCTAssertFalse(pending)
        XCTAssertTrue(h.model.authorizationRequested)
    }

    /// A type iOS leaves off the sheet stays undetermined forever. It must
    /// not hold the flow on page 2: once asked, what is left is only those.
    func testTypesTheSheetLeavesOffDoNotHoldThePage() async throws {
        let access = FakeHealthAccess()
        await access.set(unlisted: [steps])
        let h = try await makeModel(access: access)
        await h.model.start()

        await h.model.requestOnboardingHealthAccess()

        let pending = await h.model.onboardingHealthAccessPending()
        XCTAssertFalse(pending)
        XCTAssertNotNil(h.model.authorizationHint, "and the person is told where to grant it")
    }

    // MARK: - Start Exploring

    /// The last page's button is the flow's only Apply: the starter set
    /// reaches the engine, the flag is durable and the cover comes down.
    func testFinishingAppliesTheDraft() async throws {
        let h = try await makeModel()
        await h.model.start()

        await h.model.finishOnboarding()

        let applied = await h.engine.store.configuration
        XCTAssertEqual(applied.enabledTypes, TypePresets.common)
        XCTAssertEqual(h.model.appliedConfig.enabledTypes, TypePresets.common)
        XCTAssertFalse(h.model.hasPendingChanges)
        XCTAssertFalse(h.model.showsOnboarding)
        XCTAssertTrue(h.defaults.bool(forKey: "onboardingCompleted"))
        XCTAssertTrue(h.defaults.bool(forKey: "authorizationRequested"))
    }

    /// Joining a business ends the first run without an Apply: the starter set
    /// must not stay behind as changes the person never made.
    func testLeavingTheFirstRunWithoutAnApplyLeavesNoChanges() async throws {
        let h = try await makeModel()
        await h.model.start()
        XCTAssertEqual(h.model.config.enabledTypes, TypePresets.common)

        h.model.completeOnboarding()

        XCTAssertFalse(h.model.hasPendingChanges)
        XCTAssertFalse(h.model.showsOnboarding)
    }

    /// Types the person chose are theirs, and stay in the draft.
    func testLeavingTheFirstRunKeepsChosenTypes() async throws {
        let h = try await makeModel()
        await h.model.start()
        h.model.config.enabledTypes = [steps]

        h.model.completeOnboarding()

        XCTAssertEqual(h.model.config.enabledTypes, [steps])
    }

    /// Start Exploring applies with `syncNewTypes: true`: with a database in
    /// the draft (a replay on a paired install), the newly enabled types
    /// start backfilling at once. The same draft applied without it (as a
    /// Settings-only save does) starts nothing.
    func testFinishingStartsTheBackfillThatAPlainApplyDoesNot() async throws {
        // The fake records the backfill request without querying HealthKit or
        // connecting to a receiver; starting the correct work is the contract.
        let dead = URL(string: "http://127.0.0.1:9")!

        let plain = try await makeModel(flags: ["onboardingCompleted": true])
        await plain.model.start()
        plain.model.config.serverURL = dead
        plain.model.config.authToken = "token"
        plain.model.config.enabledTypes = [steps]
        let appliedPlainly = await plain.model.applyConfiguration()
        XCTAssertTrue(appliedPlainly)
        XCTAssertFalse(plain.model.backfillActive)

        let h = try await makeModel()
        await h.model.start()
        h.model.config.serverURL = dead
        h.model.config.authToken = "token"

        await h.model.finishOnboarding()

        XCTAssertTrue(h.model.backfillActive, "Start Exploring backfills what it enabled")
        // In the app (iOS refuses this scheduler's continued-processing
        // identifier, so not as that task). Let it end before the engine's
        // directory goes.
        let settled = await eventually { !h.model.isSyncingAll }
        XCTAssertTrue(settled)
        let synced = await h.access.syncedTypes
        XCTAssertTrue(synced.contains(steps))
        let wakes = await h.engine.wakeLog.recent(limit: 50)
        XCTAssertTrue(
            h.model.continuedBackfillPending
                || wakes.contains { $0.detail == "apply: backfill newly enabled types" })
    }

    func testInitialSyncReviewCannotBeAppliedThroughOnboardingReplay() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        let applied = h.model.appliedConfig
        h.model.config.serverURL = URL(string: "http://127.0.0.1:9")!
        h.model.config.authToken = "token"
        h.model.config.enabledTypes = [steps]
        h.model.isSettingUpInitialSync = true
        let staged = h.model.config

        h.model.restartOnboarding()

        XCTAssertFalse(h.model.showsOnboarding, "Settings replay waits for Sync's first Apply")
        XCTAssertFalse(h.model.onboardingIsRerun)
        XCTAssertEqual(h.model.config, staged)
        // Defense beyond the disabled button: an already queued completion
        // must not use onboarding's wholeHistory Apply to save this database.
        await h.model.finishOnboarding()
        XCTAssertTrue(h.model.isSettingUpInitialSync)
        XCTAssertEqual(h.model.config, staged)
        XCTAssertEqual(h.model.appliedConfig, applied)
        let persisted = await h.engine.store.configuration
        XCTAssertEqual(persisted, applied)
        let requests = await h.access.requests
        XCTAssertTrue(requests.isEmpty)
        XCTAssertFalse(h.model.backfillActive)
    }

    func testFinishingAnOpenReplayReturnsToPendingSyncReview() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        let applied = h.model.appliedConfig
        h.model.restartOnboarding()
        XCTAssertTrue(h.model.showsOnboarding)
        XCTAssertTrue(h.model.onboardingIsRerun)
        h.model.config.serverURL = URL(string: "http://127.0.0.1:9")!
        h.model.config.authToken = "token"
        h.model.config.enabledTypes = [steps]
        h.model.isSettingUpInitialSync = true
        let staged = h.model.config

        await h.model.finishOnboarding()

        XCTAssertFalse(h.model.showsOnboarding, "the replay exits so review remains accessible")
        XCTAssertFalse(h.model.onboardingIsRerun)
        XCTAssertTrue(h.model.isSettingUpInitialSync)
        XCTAssertEqual(h.model.config, staged)
        XCTAssertEqual(h.model.appliedConfig, applied)
        let persisted = await h.engine.store.configuration
        XCTAssertEqual(persisted, applied)
        let requests = await h.access.requests
        XCTAssertTrue(requests.isEmpty)
        XCTAssertFalse(h.model.backfillActive)
    }

    func testReviewDraftLeavesEngineUntouchedUntilApply() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        let original = h.model.config
        var setup = DatabaseSetup(applied: h.model.appliedConfig)
        setup.receivePairing(PairingPayload(
            serverURL: URL(string: "http://127.0.0.1:9")!, token: "token", userID: user))
        XCTAssertTrue(setup.commit(to: &h.model.config))
        h.model.isSettingUpInitialSync = true
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        h.model.setSyncRawTypes([steps, heartRate])
        h.model.setSyncStartDate(date)
        let whileReviewing = await h.engine.store.configuration
        XCTAssertEqual(whileReviewing, original)
        XCTAssertFalse(h.model.backfillActive)
        let plainSave = await h.model.applyConfiguration()
        XCTAssertFalse(plainSave, "Settings Save cannot bypass first sync's Apply")
        XCTAssertTrue(h.model.isSettingUpInitialSync)
        let afterPlainSave = await h.engine.store.configuration
        XCTAssertEqual(afterPlainSave, original)
        XCTAssertNotNil(h.model.config.serverURL, "Add stages the destination on the main Sync screen")
        h.model.discardChanges()
        XCTAssertFalse(h.model.isSettingUpInitialSync)
        XCTAssertFalse(h.model.hasPendingChanges, "Discard restores the applied configuration")
        XCTAssertEqual(h.model.config, original)

        h.model.setSyncRawTypes([steps])
        h.model.setSyncStartDate(date)
        setup.receivePairing(PairingPayload(
            serverURL: URL(string: "http://127.0.0.1:9")!, token: "token", userID: user))
        XCTAssertTrue(setup.commit(to: &h.model.config))
        h.model.isSettingUpInitialSync = true
        let applied = await h.model.applyDatabaseConfiguration()
        XCTAssertTrue(applied)
        XCTAssertFalse(h.model.isSettingUpInitialSync)
        XCTAssertEqual(h.model.appliedConfig.startDate, date)
        XCTAssertEqual(h.model.appliedConfig.enabledTypes, [steps])
        XCTAssertEqual(h.model.appliedConfig.userID, user)
        XCTAssertTrue(h.model.backfillActive)
        let settled = await eventually { !h.model.isSyncingAll }
        XCTAssertTrue(settled)
    }

    func testFirstDatabaseApplyStartsBackfillAfterOnboarding() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        h.model.config.serverURL = URL(string: "http://127.0.0.1:9")!
        h.model.config.authToken = "token"
        h.model.config.enabledTypes = [steps]
        let applied = await h.model.applyDatabaseConfiguration()
        XCTAssertTrue(applied)
        XCTAssertTrue(h.model.backfillActive)
        let settled = await eventually { !h.model.isSyncingAll }
        XCTAssertTrue(settled)
    }

    func testDatabaseApplyClearsAnEmptiedTokenBeforeStartingObservers() async throws {
        let stored = SyncConfiguration(serverURL: mine, authToken: "old-token")
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: stored)
        await h.model.start()
        h.model.config.authToken = nil
        let applied = await h.model.applyDatabaseConfiguration()
        XCTAssertTrue(applied)
        let token = await h.engine.store.configuration.authToken
        XCTAssertNil(token)
        XCTAssertNil(h.model.appliedConfig.authToken)
    }

    func testTestingAnUnappliedDatabaseDoesNotChangeFeatureGates() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CapabilityTestProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let result = await h.model.testConnection(url: mine, token: "draft-token", session: session)
        XCTAssertTrue(result.isSuccess)
        XCTAssertFalse(h.model.serverSupportsStats)
        XCTAssertFalse(h.model.serverSupportsReconciliation)
        XCTAssertNil(h.model.appliedConfig.serverURL)
    }

    // MARK: - Apply gating

    /// Edits on the Connections tab's pickers are staged in `config` and reach the engine only on
    /// Apply.
    func testStagedEditsReachTheEngineOnlyOnApply() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()

        h.model.config.enabledTypes.insert(steps)
        XCTAssertTrue(h.model.hasPendingChanges)
        var applied = await h.engine.store.configuration
        XCTAssertFalse(applied.enabledTypes.contains(steps), "staged, not applied")
        let requests = await h.access.requests
        XCTAssertTrue(requests.isEmpty, "and not asked about yet")

        await h.model.applyChanges()

        applied = await h.engine.store.configuration
        XCTAssertTrue(applied.enabledTypes.contains(steps))
        XCTAssertFalse(h.model.hasPendingChanges)
        let asked = await h.access.requests
        XCTAssertEqual(asked, [[steps]], "Apply is where Health access is asked for")

        h.model.config.enabledTypes = []
        h.model.discardChanges()
        XCTAssertEqual(h.model.config.enabledTypes, [steps])
    }

    /// Aggregates chosen in Sync's pickers wait for Apply like raw types, and
    /// the Apply bar counts types, not configs: Match Raw Samples gives each
    /// raw measurement its daily default and nothing else.
    func testAggregateEditsAreStagedAndCountedByType() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        let sleep = "HKCategoryTypeIdentifierSleepAnalysis"

        h.model.config.enabledTypes = [steps, heartRate, sleep]
        h.model.editAggregates(.sync) { $0.addDailyDefaults(for: h.model.rawTypes(.sync)) }
        XCTAssertEqual(h.model.pendingChangesSummary, "3 raw types · 2 aggregated types")
        let staged = h.model.config.aggregates
        XCTAssertEqual(Set(staged.map(\.typeIdentifier)), [steps, heartRate], "sleep cannot be aggregated")
        XCTAssertTrue(staged.allSatisfy(\.isDailyDefault))
        var applied = await h.engine.store.configuration
        XCTAssertTrue(applied.aggregates.isEmpty, "staged, not applied")

        await h.model.applyChanges()
        applied = await h.engine.store.configuration
        XCTAssertEqual(applied.aggregates, staged)
        XCTAssertFalse(h.model.hasPendingChanges)

        let daily = try XCTUnwrap(staged.first { $0.typeIdentifier == heartRate })
        h.model.editAggregates(.sync) {
            $0.add(AggregateConfig(typeIdentifier: heartRate, function: .max))
            $0.update(daily.with(interval: (1, .hour)))
        }
        XCTAssertEqual(h.model.pendingChangesSummary, "1 aggregated type")
        h.model.discardChanges()
        XCTAssertEqual(h.model.config.aggregates, staged)
    }

    /// Changing what an applied aggregate computes keeps its id, so Apply
    /// resets its watermark and the next sync computes it from the start;
    /// until then its status is "Waiting for Apply".
    func testChangingAnAggregateRecomputesItAfterApply() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        h.model.editAggregates(.sync) { $0.addType(steps) }
        await h.model.applyChanges()
        let daily = try XCTUnwrap(h.model.config.aggregates.first)
        await h.engine.store.recordAggregateUpload(
            configID: daily.id, newComputedThrough: Date(), buckets: 30, bytes: 1_000)
        await h.model.refresh()
        XCTAssertTrue(h.model.aggregateHasSentValues(daily))
        if case .waitingForApply = h.model.aggregateStatus(daily) { XCTFail("applied, not waiting") }

        let weekly = daily.with(interval: (1, .week))
        h.model.editAggregates(.sync) { $0.update(weekly) }
        XCTAssertEqual(h.model.aggregateStatus(weekly), .waitingForApply)
        XCTAssertFalse(h.model.aggregateHasSentValues(weekly), "the new one has sent nothing")

        await h.model.applyChanges()
        let state = await h.engine.store.aggregateState(for: daily.id)
        XCTAssertNil(state.computedThrough, "a different aggregate starts over")
    }

    /// The export's aggregates are its own: editing them stages nothing for
    /// Sync, and Sync's edits do not reach the export draft.
    func testExportAggregatesNeverTouchSync() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        h.model.editAggregates(.export) { $0.addType(steps) }
        XCTAssertEqual(h.model.export.draft.aggregates.map(\.typeIdentifier), [steps])
        XCTAssertTrue(h.model.config.aggregates.isEmpty)
        XCTAssertFalse(h.model.hasPendingChanges)

        h.model.editAggregates(.sync) { $0.addType(heartRate) }
        XCTAssertEqual(h.model.export.draft.aggregates.map(\.typeIdentifier), [steps])
    }

    /// A draft pointing at another database than the stored progress belongs
    /// to applies nothing until the person chooses; cancelling leaves the
    /// engine where it was.
    func testADifferentDatabaseWaitsForTheChoice() async throws {
        var stored = SyncConfiguration(enabledTypes: [steps], serverURL: mine, authToken: "own")
        stored.userID = user
        let h = try await makeModel(
            flags: ["onboardingCompleted": true, "authorizationRequested": true],
            stored: stored, progress: true)
        await h.model.start()
        XCTAssertNil(h.model.pendingServerChange)

        h.model.config.serverURL = URL(string: "https://other.example.test")!
        let applied = await h.model.applyConfiguration(syncNewTypes: true)

        XCTAssertFalse(applied)
        XCTAssertNotNil(h.model.pendingServerChange)
        var engineConfig = await h.engine.store.configuration
        XCTAssertEqual(engineConfig.serverURL, mine)
        XCTAssertEqual(h.model.appliedConfig.serverURL, mine)

        h.model.cancelServerChange()
        XCTAssertNil(h.model.pendingServerChange)
        engineConfig = await h.engine.store.configuration
        XCTAssertEqual(engineConfig.serverURL, mine)
    }

    // MARK: - Saved databases

    func testScopedKeychainCredentialsSurviveReopenAndUnpairIndividually() throws {
        let service = "PulsHealthSavedDestinationTests.\(UUID())"
        let tokens = KeychainTokenStore(service: service)
        let a = UUID(), b = UUID()
        defer {
            try? tokens.setToken(nil, for: a)
            try? tokens.setToken(nil, for: b)
        }
        do { try tokens.setToken("fixture-alpha", for: a) }
        catch KeychainTokenStore.Failure.status(let status)
            where status == errSecMissingEntitlement || status == errSecInteractionNotAllowed {
            throw XCTSkip("This simulator host has no Keychain access; device acceptance remains required")
        }
        try tokens.setToken("fixture-beta", for: b)
        let reopened = KeychainTokenStore(service: service)
        XCTAssertEqual(try reopened.token(for: a), "fixture-alpha")
        XCTAssertEqual(try reopened.token(for: b), "fixture-beta")
        try reopened.setToken(nil, for: a)
        XCTAssertNil(try reopened.token(for: a))
        XCTAssertEqual(try reopened.token(for: b), "fixture-beta")
        XCTAssertNil(try reopened.token())
    }

    func testAccountProfileSavePreservesDifferentDestinationDraftWithoutHealthRequests() async throws {
        var stored = SyncConfiguration()
        stored.serverURL = URL(string: "https://sync.pulshealth.com")!
        stored.authToken = "fixture-sync-token"
        stored.userID = user
        stored.signedInDatabaseURL = stored.serverURL
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: stored)
        await h.model.start()
        h.model.config.serverURL = mine
        h.model.config.userName = "Different draft"
        let profile = AccountProfile(userID: user, name: "Account name", email: "person@example.test")
        let saved = await h.model.updateAppliedAccountProfile(profile)
        XCTAssertTrue(saved)
        XCTAssertEqual(h.model.config.serverURL, mine)
        XCTAssertEqual(h.model.config.userName, "Different draft")
        XCTAssertEqual(h.model.appliedConfig.userName, "Account name")
        let persisted = await h.engine.store.configuration
        XCTAssertEqual(persisted.userName, "Account name")
        let requests = await h.access.requests
        XCTAssertTrue(requests.isEmpty)
    }

    func testUserPageRendersOptionalLocalAndAccountProfiles() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        for signedIn in [false, true] {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [AccountFixtureProtocol.self]
            let account = UserAccount(credentials: InMemoryTokenStore(token: signedIn ? "fixture-account-session" : nil),
                                      session: URLSession(configuration: configuration))
            await account.restore()
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 393, height: 1100)
            let controller = UIHostingController(rootView: NavigationStack { UserView(account: account) }.environment(h.model))
            window.rootViewController = controller
            window.makeKeyAndVisible()
            controller.view.frame = window.bounds
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(250))
            let image = UIGraphicsImageRenderer(size: window.bounds.size).image { context in
                controller.view.layer.render(in: context.cgContext)
            }
            XCTAssertNotNil(image.cgImage)
            let attachment = XCTAttachment(image: image)
            attachment.name = signedIn ? "User settings signed in" : "User settings optional local profile"
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTAssertEqual(account.hasSession, signedIn)
            XCTAssertNil(h.model.config.serverURL)
            window.isHidden = true
        }
    }

    func testServerScreensRenderOnPhoneAndPadWithSeveralServers() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        await add(mine, token: "fixture-alpha", to: h.model)
        await add(second, token: "fixture-beta", to: h.model)

        // Render the real screen over isolated state; no health samples, sockets
        // or production credentials enter this layout smoke test.
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        for size in [CGSize(width: 393, height: 852), CGSize(width: 1024, height: 1366)] {
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: size)
            let controller = UIHostingController(rootView:
                NavigationStack { ServerSettingsView(scanOnArrival: false) }.environment(h.model))
            window.rootViewController = controller
            window.makeKeyAndVisible()
            controller.view.frame = window.bounds
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
            let image = UIGraphicsImageRenderer(size: size).image { context in
                controller.view.layer.render(in: context.cgContext)
            }
            let pixels = try XCTUnwrap(image.cgImage?.dataProvider?.data)
            let data = pixels as Data
            let colors = Set(stride(from: 0, to: data.count - 4, by: 400).map {
                data.subdata(in: $0..<($0 + 4))
            })
            XCTAssertGreaterThan(colors.count, 4, "The screen must render content, not a blank attachment")
            let attachment = XCTAttachment(image: image)
            attachment.name = "Connection details \(Int(size.width))"
            attachment.lifetime = .keepAlways
            add(attachment)
            XCTAssertEqual(h.model.connections.count, 2)
            window.isHidden = true
        }
    }

    /// No single server is the one in use: each has its own types, progress and
    /// key, and all of them are there again at the next launch.
    func testServersSyncSideBySideAndSurviveARelaunch() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true, "authorizationRequested": true])
        await h.model.start()
        let first = await add(mine, token: "first-token", types: [steps], to: h.model)
        XCTAssertEqual(first.id, ServerModel.firstID, "the first server fills the place that was empty")
        await first.engine.store.update(steps) { $0.totalSamplesExported = 11 }
        let other = await add(second, token: "second-token", types: [steps, heartRate], to: h.model)
        await other.engine.store.update(steps) { $0.totalSamplesExported = 22 }
        XCTAssertTrue(h.model.server === other, "the new one is on screen")
        for server in [first, other] {
            XCTAssertTrue(server.configured)
            await server.engine.store.persistNow()
        }

        let again = try await makeModel(
            flags: ["onboardingCompleted": true, "authorizationRequested": true], after: h)
        await again.model.start()
        XCTAssertEqual(again.model.connections.map(\.id), [first.id, other.id])
        XCTAssertEqual(again.model.connections.map(\.appliedConfig.serverURL), [mine, second])
        XCTAssertEqual(again.model.connections.map(\.appliedConfig.authToken), ["first-token", "second-token"])
        XCTAssertEqual(again.model.connections.map(\.appliedConfig.enabledTypes), [[steps], [steps, heartRate]])
        XCTAssertTrue(again.model.connections.allSatisfy(\.configured))
        var sent: [Int] = []
        var devices: Set<String> = []
        for server in again.model.connections {
            sent.append(await server.engine.store.state(for: steps).totalSamplesExported)
            devices.insert(await server.engine.store.deviceID)
        }
        XCTAssertEqual(sent, [11, 22])
        XCTAssertEqual(devices.count, 1, "every server knows this iPhone by one ID")
        XCTAssertEqual(again.model.syncedTypes, [steps, heartRate])
    }

    /// Updating the app: the server in use is untouched and stays in use. One
    /// that was only saved is there, and sends nothing until it is resumed.
    func testAnInactiveServerIsPausedByTheUpdateUntilItIsResumed() async throws {
        let h = try await makeModel(
            flags: ["onboardingCompleted": true, "authorizationRequested": true],
            stored: SyncConfiguration(enabledTypes: [steps], serverURL: mine, authToken: "own", userID: user),
            inactive: SyncConfiguration(
                enabledTypes: [steps, heartRate], serverURL: second, authToken: "old", userID: user,
                signedInDatabaseURL: second))
        await h.model.start()
        XCTAssertEqual(h.model.connections.map(\.name), ["mine.example.test", "second.example.test"])
        XCTAssertEqual(h.model.connections.map(\.appliedConfig.isSignedInDatabase), [false, true])
        let own = h.model.connections[0], saved = h.model.connections[1]
        XCTAssertTrue(h.model.server === own)
        XCTAssertFalse(own.isPaused)
        XCTAssertTrue(own.configured)
        XCTAssertEqual(own.appliedConfig.authToken, "own")
        var progress = await own.engine.store.state(for: steps).totalSamplesExported
        XCTAssertEqual(progress, 10)

        XCTAssertTrue(saved.isPaused)
        XCTAssertFalse(saved.configured)
        let maySync = await saved.engine.store.configuration.isPaused
        XCTAssertTrue(maySync)
        XCTAssertEqual(saved.appliedConfig.authToken, "old")
        XCTAssertEqual(saved.appliedConfig.enabledTypes, [steps, heartRate])
        progress = await saved.engine.store.state(for: steps).totalSamplesExported
        XCTAssertEqual(progress, 3)

        await saved.resume()
        XCTAssertFalse(saved.isPaused)
        XCTAssertTrue(saved.configured)
        XCTAssertTrue(own.configured)
        await saved.pause()
        XCTAssertFalse(saved.configured)
        let stored = await saved.engine.store.configuration
        XCTAssertTrue(stored.isPaused)
    }

    /// Free's five types are for all of a person's servers together, and a type
    /// that goes to two counts once.
    func testTheFreeLimitCountsEveryServer() async throws {
        let types = HealthTypeCatalog.all.prefix(6).map(\.identifier)
        let h = try await makeModel(flags: ["onboardingCompleted": true], pro: false)
        await h.model.start()
        let first = await add(mine, token: "first-token", types: Set(types[..<4]), to: h.model)
        let other = await add(second, token: "second-token", types: Set(types[3..<5]), to: h.model)
        XCTAssertFalse(h.model.showsPro)
        XCTAssertFalse(first.syncPausedByPlan)
        XCTAssertFalse(other.syncPausedByPlan)

        other.setSyncRawTypes(Set(types[3...]))
        XCTAssertEqual(other.config.enabledTypes, Set(types[3..<5]), "a sixth type needs Pro")
        XCTAssertTrue(h.model.showsPro)
        XCTAssertEqual(h.model.proContext, .syncTypes)
        h.model.showsPro = false
        first.setSyncRawTypes(Set(types[1..<5]))
        XCTAssertEqual(first.config.enabledTypes, Set(types[1..<5]), "one that is sent already does not")
        h.model.discardChanges(of: first)

        // A paused server sends nothing, so it leaves room.
        await first.pause()
        other.setSyncRawTypes(Set(types[1...]))
        XCTAssertFalse(h.model.showsPro)
        let applied = await other.applyConfiguration()
        XCTAssertTrue(applied)
        await first.resume()
        XCTAssertTrue(first.isPaused, "both together would be six")
        XCTAssertTrue(h.model.showsPro)
    }

    func testTwoUsersOnOneServerAreTwoConnections() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        let first = await add(mine, token: "first-token", to: h.model)
        let other = await add(mine, token: "second-token", user: otherUser, to: h.model)
        XCTAssertEqual(h.model.connections.count, 2)
        XCTAssertEqual(first.appliedConfig.authToken, "first-token")
        XCTAssertEqual(other.appliedConfig.authToken, "second-token")

        // A new code for one the app has: its key changes, nothing is added, and
        // it sends again if it was paused.
        await first.pause()
        var setup = DatabaseSetup(applied: SyncConfiguration(), preferred: .own)
        setup.receivePairing(PairingPayload(serverURL: mine, token: "newer-token", userID: user))
        let problem = await h.model.connect(setup)
        XCTAssertNil(problem)
        XCTAssertEqual(h.model.servers.count, 2)
        XCTAssertTrue(h.model.server === first)
        XCTAssertFalse(first.isSettingUpInitialSync)
        XCTAssertEqual(first.appliedConfig.authToken, "newer-token")
        XCTAssertFalse(first.isPaused)
        XCTAssertEqual(other.appliedConfig.authToken, "second-token")
    }

    /// A server that was never applied leaves nothing behind.
    func testDiscardingANewServerDropsIt() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        let first = await add(mine, token: "first-token", types: [steps], to: h.model)
        var setup = DatabaseSetup(applied: SyncConfiguration(), preferred: .own)
        setup.receivePairing(PairingPayload(serverURL: second, token: "second-token", userID: user))
        let problem = await h.model.connect(setup)
        XCTAssertNil(problem)
        XCTAssertEqual(h.model.servers.count, 2)
        XCTAssertEqual(h.model.connections.count, 1, "nothing is applied before Apply")
        XCTAssertTrue(h.model.config.observedTypeIdentifiers.isEmpty, "what it gets is chosen, not copied")
        h.model.discardChanges()
        XCTAssertEqual(h.model.servers.count, 1)
        XCTAssertTrue(h.model.server === first)
        XCTAssertEqual(h.model.appliedConfig.enabledTypes, [steps])
    }

    func testRemovingAServerLeavesTheOthersAlone() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        let first = await add(mine, token: "first-token", types: [steps], to: h.model)
        let other = await add(second, token: "second-token", types: [heartRate], to: h.model)
        let before = other.appliedConfig
        other.config.userName = "Unsaved draft"

        // Also the first, whose place stays for the next server.
        let removedFirst = await h.model.removeConnection(first)
        XCTAssertTrue(removedFirst)
        XCTAssertEqual(h.model.connections.map(\.id), [other.id])
        XCTAssertTrue(h.model.server === other)
        XCTAssertEqual(other.appliedConfig, before)
        XCTAssertEqual(other.config.userName, "Unsaved draft")

        let removedOther = await h.model.removeConnection(other)
        XCTAssertTrue(removedOther)
        XCTAssertTrue(h.model.connections.isEmpty)
        XCTAssertEqual(h.model.servers.count, 1)
        XCTAssertNil(h.model.appliedConfig.serverURL)
        XCTAssertNil(h.model.appliedConfig.authToken)
        let folder = try XCTUnwrap(other.folder)
        let gone = await eventually { !FileManager.default.fileExists(atPath: folder.path) }
        XCTAssertTrue(gone, "nothing of it stays on the iPhone")
    }

    /// iOS reports the tap that starts the app before there is anything on screen.
    func testATapThatStartsTheAppIsNotLost() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        h.model.sharing.returnToConnections = UUID()
        h.model.memberships.connectionToOpen = UUID()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: RootView().environment(h.model))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        let isTaken = await eventually {
            h.model.sharing.returnToConnections == nil && h.model.memberships.connectionToOpen == nil
        }
        XCTAssertTrue(isTaken)
    }

    /// Each server has its own reminder, and one that is paused or gone has none.
    func testEveryServerThatSendsHasItsReminder() async throws {
        let center = RecordingReminderCenter()
        let h = try await makeModel(flags: ["onboardingCompleted": true], reminders: center)
        await h.model.start()
        h.model.reminders.update(memberships: [])
        let first = await add(mine, token: "first-token", types: [steps], to: h.model)
        let other = await add(second, token: "second-token", types: [heartRate], to: h.model)
        func titles() -> [String]? { center.sets.last?.map(\.title) }

        await first.engine.store.update(steps) { $0.lastSyncAt = Date() }
        await first.refresh()
        var isSet = await eventually { titles() == ["\(first.name) stopped getting data"] }
        XCTAssertTrue(isSet, "Nothing was ever sent to the other")

        await other.engine.store.update(heartRate) { $0.lastSyncAt = Date() }
        await other.refresh()
        isSet = await eventually { titles() == ["2 connections stopped getting data"] }
        XCTAssertTrue(isSet)

        await first.pause()
        isSet = await eventually { titles() == ["\(other.name) stopped getting data"] }
        XCTAssertTrue(isSet)
        let removed = await h.model.removeConnection(other)
        XCTAssertTrue(removed)
        isSet = await eventually { titles() == [] }
        XCTAssertTrue(isSet)
    }

    func testRepeatedConnectionActionsAreBlockedWhileApplyAwaitsHealthAccess() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        h.model.config.serverURL = mine
        h.model.config.authToken = "test-token"
        let applied = await h.model.applyConfiguration()
        XCTAssertTrue(applied)
        let server = h.model.server

        await h.access.pauseNextRequest()
        h.model.config.enabledTypes = [steps]
        let applying = Task { await h.model.applyConfiguration() }
        let paused = await eventually { await h.access.hasPausedRequest }
        XCTAssertTrue(paused)
        XCTAssertTrue(h.model.isUpdatingConnection)
        let repeatedApply = await h.model.applyConfiguration()
        let removed = await h.model.removeConnection(server)
        XCTAssertFalse(repeatedApply)
        XCTAssertFalse(removed)
        let refusedTest = await h.model.testConnection(url: mine, token: "test-token")
        if case .unreachable = refusedTest {} else { XCTFail("tests cannot start during a connection change") }
        XCTAssertEqual(h.model.activeConnectionTests, 0)
        XCTAssertTrue(server.isConnected)
        await h.access.resumeRequest()
        let finished = await applying.value
        XCTAssertTrue(finished)
        XCTAssertFalse(h.model.isUpdatingConnection)
    }

    func testConnectionProbeBlocksRemovalUntilTheWholeTestFinishes() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        let server = await add(mine, token: "first-token", to: h.model)

        await PausedConnectionTestProtocol.gate.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PausedConnectionTestProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let testing = Task {
            await h.model.testConnection(url: mine, token: "first-token", session: session)
        }
        let gotCapabilities = await eventually {
            await PausedConnectionTestProtocol.gate.hasSeen("GET")
        }
        XCTAssertTrue(gotCapabilities)
        XCTAssertEqual(h.model.activeConnectionTests, 1)
        let blocked = await h.model.removeConnection(server)
        XCTAssertFalse(blocked)
        XCTAssertTrue(server.isConnected)

        // A 404 starts the POST probe; the lease must cover that phase too.
        await PausedConnectionTestProtocol.gate.release("GET")
        let gotProbe = await eventually {
            await PausedConnectionTestProtocol.gate.hasSeen("POST")
        }
        XCTAssertTrue(gotProbe)
        let blockedDuringProbe = await h.model.removeConnection(server)
        XCTAssertFalse(blockedDuringProbe)
        XCTAssertEqual(h.model.activeConnectionTests, 1)
        await PausedConnectionTestProtocol.gate.release("POST")
        let result = await testing.value
        XCTAssertEqual(result, .okNoCapabilities)
        XCTAssertEqual(h.model.activeConnectionTests, 0)

        let removed = await h.model.removeConnection(server)
        XCTAssertTrue(removed)
        XCTAssertNil(h.model.lastConnectionTest, "the old test says nothing about the next server")
    }

    // MARK: - Pairing links

    /// First one wins: a second link while the first awaits an answer is
    /// dropped, and Continue delivers only the payload the prompt named.
    /// Accepting fills nothing; during the flow the payload waits, and once
    /// the flow is done it is handed to Connections → Database exactly once.
    func testAPairingLinkDuringTheFlowWaitsForItAndTheFirstLinkWins() async throws {
        let h = try await makeModel()
        await h.model.start()
        XCTAssertTrue(h.model.showsOnboarding)
        let first = payload(host: "first.example.test")
        let second = payload(host: "second.example.test")

        h.model.handleIncomingURL(pairingLink(host: "first.example.test"))
        let prompted = await eventually { h.model.pairingLinkPrompt == .confirm(first) }
        XCTAssertTrue(prompted)

        h.model.handleIncomingURL(pairingLink(host: "second.example.test"))
        let ignored = await eventually {
            await h.engine.eventLog.recent(limit: 100)
                .contains { $0.message.hasPrefix("Pairing link ignored") }
        }
        XCTAssertTrue(ignored)
        XCTAssertEqual(h.model.pairingLinkPrompt, .confirm(first))

        h.model.confirmPairingLink(second)
        XCTAssertEqual(h.model.pairingLinkPrompt, .confirm(first), "not the payload on screen")
        XCTAssertNil(h.model.confirmedPairing)

        h.model.confirmPairingLink(first)
        XCTAssertNil(h.model.pairingLinkPrompt)
        XCTAssertEqual(h.model.confirmedPairing, first)
        XCTAssertFalse(h.model.pairingAwaitsSyncTab, "the flow is still up")
        XCTAssertNil(h.model.config.serverURL, "a link fills nothing by itself")
        let engineConfig = await h.engine.store.configuration
        XCTAssertNil(engineConfig.serverURL)

        await h.model.finishOnboarding()

        XCTAssertTrue(h.model.pairingAwaitsSyncTab)
        XCTAssertEqual(h.model.takeConfirmedPairing(), first)
        XCTAssertNil(h.model.takeConfirmedPairing())
        XCTAssertFalse(h.model.pairingAwaitsSyncTab)
    }

    /// A link can be what launches the app. Its prompt waits for `start()`,
    /// which may take the flow down — and then accepting leads straight to
    /// Connections → Database.
    func testALaunchLinkWaitsForStartBeforeDecidingWhereItGoes() async throws {
        let h = try await makeModel(stored: SyncConfiguration(serverURL: mine, authToken: "own"))
        XCTAssertTrue(h.model.showsOnboarding, "init's guess")
        let link = payload(host: "next.example.test")

        h.model.handleIncomingURL(pairingLink(host: "next.example.test"))
        let prompted = await eventually { h.model.pairingLinkPrompt == .confirm(link) }
        XCTAssertTrue(prompted)
        XCTAssertFalse(h.model.showsOnboarding, "corrected before the prompt came up")

        h.model.confirmPairingLink(link)
        XCTAssertTrue(h.model.pairingAwaitsSyncTab)
    }

    /// With the app installed, iOS hands it the web address people were sent
    /// (`associated-domains` in project.yml), not the `puls://` link.
    func testAWebAddressOpensWhatItsLinkWould() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        let request = PulsHealthDatabase.viewerURL.absoluteString + "/collect/\(user)#" + String(repeating: "a", count: 43)
        h.model.handleIncomingURL(try XCTUnwrap(URL(string: request)))
        XCTAssertEqual(h.model.sharing.invitation?.id.uuidString.lowercased(), user)
        h.model.sharing.invitation = nil

        let once = oneTimeLink().absoluteString.replacingOccurrences(of: "puls://once?", with: "https://pulshealth.com/once/#")
        h.model.handleIncomingURL(try XCTUnwrap(URL(string: once)))
        let offered = await eventually { h.model.oneTime.review != nil }
        XCTAssertTrue(offered)
        h.model.oneTime.close()

        let setup = setupLink(host: "sync.example.test").absoluteString
            .replacingOccurrences(of: "puls://pair?", with: "https://pulshealth.com/setup/#")
        h.model.handleIncomingURL(try XCTUnwrap(URL(string: setup)))
        let reviewed = await eventually { h.model.setupReview != nil }
        XCTAssertTrue(reviewed)
        XCTAssertNil(h.model.appliedConfig.serverURL, "a link applies nothing by itself")
        h.model.dismissSetup()

        for other in ["https://pulshealth.com/blog/", "https://example.test/setup/#" + setup.split(separator: "#")[1]] {
            h.model.handleIncomingURL(try XCTUnwrap(URL(string: other)))
        }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(h.model.setupReview)
        XCTAssertNil(h.model.pairingLinkPrompt)
    }

    func testAnUnusableLinkIsRejectedAndOtherSchemesIgnored() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()

        h.model.handleIncomingURL(URL(string: "https://example.test/pair?token=t")!)
        h.model.handleIncomingURL(URL(string: "puls://pair?url=https://x.example.test&token=t&user=nope")!)

        let rejected = await eventually {
            if case .rejected = h.model.pairingLinkPrompt { return true }
            return false
        }
        XCTAssertTrue(rejected)
        h.model.dismissPairingLink()
        XCTAssertNil(h.model.pairingLinkPrompt)
        XCTAssertNil(h.model.confirmedPairing)
    }

    // MARK: - Setup links

    private let weight = "HKQuantityTypeIdentifierBodyMass"
    private let workouts = HealthTypeCatalog.workoutIdentifier

    /// Weight, workouts with everything, and daily steps.
    private func setupLink(host: String) -> URL {
        URL(string: pairingLink(host: host).absoluteString
            + "&types=\(weight),\(workouts)&daily=\(steps)&workouts=enhanced,routes")!
    }

    /// A session whose every request is answered by `answer`, never a socket.
    private func session(_ answer: URLProtocol.Type) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [answer]
        let session = URLSession(configuration: configuration)
        cleanups.append { session.invalidateAndCancel() }
        return session
    }

    private func openSetupLink(_ h: Harness, host: String) async throws -> SetupLinkReview {
        h.model.handleIncomingURL(setupLink(host: host))
        let opened = await eventually { h.model.setupReview != nil }
        XCTAssertTrue(opened)
        return try XCTUnwrap(h.model.setupReview)
    }

    /// The link is untrusted: until Continue it is a screen and nothing more.
    /// The server it names is not contacted, and no second link, of either
    /// kind, can take the place of the one on screen.
    func testASetupLinkOnlyOpensItsReviewAndTheFirstLinkWins() async throws {
        let h = try await makeModel(
            flags: ["onboardingCompleted": true],
            stored: SyncConfiguration(enabledTypes: [heartRate], serverURL: mine, authToken: "own"))
        await h.model.start()
        let before = h.model.appliedConfig

        let review = try await openSetupLink(h, host: "first.example.test")
        XCTAssertEqual(review.serverLabel, "first.example.test")
        XCTAssertFalse(review.keepsConnection)
        XCTAssertTrue(review.notices.isEmpty, "one more server is the ordinary case")
        XCTAssertNil(h.model.pairingLinkPrompt, "one screen, not a prompt and a screen")

        h.model.handleIncomingURL(setupLink(host: "second.example.test"))
        h.model.handleIncomingURL(pairingLink(host: "third.example.test"))
        let ignored = await eventually {
            await h.engine.eventLog.recent(limit: 100)
                .filter { $0.message.hasPrefix("Pairing link ignored") }.count == 2
        }
        XCTAssertTrue(ignored)
        XCTAssertEqual(h.model.setupReview, review)
        XCTAssertNil(h.model.pairingLinkPrompt)

        XCTAssertNil(h.model.lastConnectionTest)
        let requests = await h.access.requests
        XCTAssertTrue(requests.isEmpty)
        let log = await h.engine.eventLog.recent(limit: 100)
        XCTAssertFalse(log.contains { $0.message.contains("t-first") }, "the token is never logged")

        h.model.dismissSetup()
        XCTAssertNil(h.model.setupReview)
        XCTAssertEqual(h.model.config, before)
        let stored = await h.engine.store.configuration
        XCTAssertEqual(stored, before)
    }

    /// The whole setup of someone who has just installed the app: Continue
    /// applies the link, asks iOS about the types it names and no others,
    /// starts the backfill and ends the first-run flow.
    func testContinueDuringFirstRunIsTheWholeSetup() async throws {
        let h = try await makeModel(pro: false)
        await h.model.start()
        XCTAssertTrue(h.model.showsOnboarding)
        let review = try await openSetupLink(h, host: "sync.example.test")

        await h.model.acceptSetup(session: session(CapabilityTestProtocol.self))

        XCTAssertNil(h.model.setupProblem)
        XCTAssertNil(h.model.setupReview)
        XCTAssertFalse(h.model.showsOnboarding)
        XCTAssertTrue(h.defaults.bool(forKey: "onboardingCompleted"))
        let applied = await h.engine.store.configuration
        XCTAssertEqual(applied.serverURL?.host, "sync.example.test")
        XCTAssertEqual(applied.userID, user)
        XCTAssertEqual(applied.enabledTypes, [weight, workouts], "not the flow's starter set")
        XCTAssertEqual(applied.aggregates.map(\.typeIdentifier), [steps])
        XCTAssertTrue(applied.includeWorkoutEnhancedData)
        XCTAssertTrue(applied.includeWorkoutRoutes)
        XCTAssertEqual(h.model.config, h.model.appliedConfig)

        let asked = await h.access.requests
        XCTAssertEqual(asked.count, 1)
        XCTAssertEqual(
            Set(asked.joined()),
            ExportSelection(configuration: applied).readAuthorizationIdentifiers)
        let settled = await eventually { !h.model.isSyncingAll }
        XCTAssertTrue(settled)
        let synced = await h.access.syncedTypes
        XCTAssertEqual(Set(synced), [weight, workouts])
        XCTAssertEqual(review.selection.typeIdentifiers.count, 3, "within the Free plan's five")
    }

    /// What was switched off is neither applied nor asked about.
    func testContinueAppliesOnlyWhatWasLeftOn() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        _ = try await openSetupLink(h, host: "sync.example.test")
        h.model.editSetup { $0.set(weight, included: false) }
        h.model.editSetup { $0.includesRoutes = false }

        await h.model.acceptSetup(session: session(CapabilityTestProtocol.self))

        XCTAssertEqual(h.model.appliedConfig.enabledTypes, [workouts])
        XCTAssertFalse(h.model.appliedConfig.includeWorkoutRoutes)
        XCTAssertTrue(h.model.appliedConfig.includeWorkoutEnhancedData)
        let asked = await h.access.requests
        XCTAssertFalse(Set(asked.joined()).contains(weight))
        let settled = await eventually { !h.model.isSyncingAll }
        XCTAssertTrue(settled)
    }

    /// A link always adds a server. The person's own goes on sending what it did,
    /// and the profile entered for it goes nowhere else.
    func testASetupLinkAddsAServerAndLeavesTheOwnOneSyncing() async throws {
        var own = SyncConfiguration(enabledTypes: [heartRate], serverURL: mine, authToken: "own")
        own.userName = "Test Person"
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: own, progress: true)
        await h.model.start()
        let first = h.model.server
        let before = first.appliedConfig
        _ = try await openSetupLink(h, host: "sync.example.test")

        await h.model.acceptSetup(session: session(CapabilityTestProtocol.self))

        XCTAssertNil(h.model.setupProblem)
        XCTAssertNil(h.model.pendingServerChange, "the review was the question")
        let added = h.model.server
        XCTAssertFalse(added === first)
        XCTAssertEqual(h.model.connections.count, 2)
        XCTAssertNil(added.appliedConfig.userName)
        XCTAssertTrue(added.appliedConfig.isSetUpByLink)
        let settled = await eventually { !added.isSyncingAll }
        XCTAssertTrue(settled)
        XCTAssertTrue(first.configured)
        XCTAssertTrue(added.configured)
        XCTAssertEqual(first.appliedConfig, before)
        XCTAssertEqual(first.config, before)
        let progress = await first.engine.store.state(for: steps)
        XCTAssertEqual(progress.totalSamplesExported, 10)

        // A second link for the same person on another server is a third.
        _ = try await openSetupLink(h, host: "third.example.test")
        await h.model.acceptSetup(session: session(CapabilityTestProtocol.self))
        XCTAssertEqual(h.model.connections.map(\.name), ["mine.example.test", "sync.example.test", "third.example.test"])
        let last = await eventually { !h.model.isSyncingAll }
        XCTAssertTrue(last)
    }

    /// An expired link says so and changes nothing, edits in progress
    /// included; the review stays up to try again or cancel.
    func testALinkTheServerTurnsDownChangesNothing() async throws {
        let h = try await makeModel(
            flags: ["onboardingCompleted": true],
            stored: SyncConfiguration(enabledTypes: [heartRate], serverURL: mine, authToken: "own"))
        await h.model.start()
        let applied = h.model.appliedConfig
        h.model.config.enabledTypes.insert(steps)
        let draft = h.model.config
        let review = try await openSetupLink(h, host: "sync.example.test")

        await h.model.acceptSetup(session: session(UnauthorizedTestProtocol.self))

        XCTAssertEqual(h.model.setupProblem, SetupLinkReview.problem(for: .tokenRejected))
        XCTAssertEqual(h.model.servers.count, 1)
        XCTAssertEqual(h.model.setupReview, review)
        XCTAssertFalse(h.model.isAcceptingSetup)
        XCTAssertEqual(h.model.appliedConfig, applied)
        XCTAssertEqual(h.model.config, draft)
        let requests = await h.access.requests
        XCTAssertTrue(requests.isEmpty)
    }

    /// The Free limit holds here as everywhere: five are chosen to start with,
    /// and the server hears nothing while more are switched on.
    func testAnOverLimitSetupLinkStartsWithFiveAndDoesNotContinueWithMore() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true], pro: false)
        await h.model.start()
        let six = HealthTypeCatalog.all.prefix(6).map(\.identifier)
        h.model.handleIncomingURL(try XCTUnwrap(URL(
            string: pairingLink(host: "sync.example.test").absoluteString + "&types=\(six.joined(separator: ","))")))
        let opened = await eventually { h.model.setupReview != nil }
        XCTAssertTrue(opened)
        let review = try XCTUnwrap(h.model.setupReview)
        XCTAssertEqual(review.selection.typeIdentifiers.count, 5)
        XCTAssertTrue(review.canContinue(.free))
        h.model.editSetup { review in six.forEach { review.set($0, included: true) } }

        await h.model.acceptSetup(session: session(CapabilityTestProtocol.self))

        XCTAssertNotNil(h.model.setupReview)
        XCTAssertNil(h.model.lastConnectionTest)
        XCTAssertNil(h.model.appliedConfig.serverURL)
        XCTAssertFalse(h.model.showsPro, "the review explains it itself")
    }

    // MARK: - Asking for data

    private struct Inviting: ServerCapabilitiesReading {
        func serverCapabilities() async throws -> ServerCapabilities {
            ServerCapabilities(protocolVersions: [1], features: ["batches", "invitations"])
        }
    }

    /// The link asks for what was chosen and holds the key the server made for
    /// that person, never the phone's own.
    func testARequestLinkHoldsAKeyOfItsOwn() async throws {
        let h = try await makeModel(
            flags: ["onboardingCompleted": true],
            stored: SyncConfiguration(enabledTypes: [heartRate], serverURL: mine, authToken: "own"),
            capabilities: Inviting())
        await h.model.start()
        let server = h.model.server
        server.invitationSession = PreviewInvitations.session()
        await server.refreshServerCapabilities()
        XCTAssertNil(server.requestProblem)
        XCTAssertEqual(h.model.requestServers.map(\.id), [server.id])

        var draft = RequestDraft()
        draft.raw = [heartRate, HealthTypeCatalog.workoutIdentifier]
        draft.aggregates = [
            try XCTUnwrap(AggregateConfig.dailyDefault(for: "HKQuantityTypeIdentifierStepCount")),
            AggregateConfig(typeIdentifier: heartRate, function: .max, intervalUnit: .hour, deviceFilter: .watch),
        ]
        draft.name = " Sam\n"
        let link = try await server.requestLink(for: draft)
        XCTAssertFalse(link.absoluteString.contains("token=own"))
        let payload = try PairingPayload.parse(link.absoluteString).get()
        XCTAssertEqual(payload.serverURL, mine)
        XCTAssertEqual(payload.token, PreviewInvitations.token)
        XCTAssertEqual(payload.userID, PreviewInvitations.userID)
        XCTAssertEqual(payload.selection, draft.selection)
        XCTAssertEqual(payload.selection?.aggregates.map(\.function), [.max], "and the choice made for a type")
        XCTAssertEqual(payload.name, "Sam")
        XCTAssertNil(payload.message)
        XCTAssertFalse(draft.selection.includesRoutes, "nobody is asked for routes by default")

        // A paused server is not contacted at all.
        await server.pause()
        XCTAssertEqual(server.requestProblem, "Paused")
    }

    /// PulsHealth's own server keeps readings and aggregates, not workouts.
    func testAPulsHealthRequestSaysWhatItCannotTake() throws {
        var draft = RequestDraft()
        draft.raw = [heartRate]
        draft.aggregates = [try XCTUnwrap(AggregateConfig.dailyDefault(for: "HKQuantityTypeIdentifierStepCount"))]
        XCTAssertNil(draft.pulsHealthProblem)
        XCTAssertEqual(draft.metrics.map(\.function), ["raw", "sum"])
        draft.aggregates.append(AggregateConfig(typeIdentifier: heartRate, function: .max))
        for unit in [AggregateIntervalUnit.hour, .week, .month] {
            for devices in AggregateDeviceFilter.allCases {
                draft.aggregates.append(AggregateConfig(
                    typeIdentifier: heartRate, function: .average, intervalUnit: unit, deviceFilter: devices))
            }
        }
        XCTAssertNil(draft.pulsHealthProblem, "any kind of value, period and device")
        XCTAssertEqual(Set(draft.metrics.map(\.id)).count, 12)
        draft.aggregates.append(AggregateConfig(
            typeIdentifier: heartRate, function: .average, intervalValue: 5, intervalUnit: .minute))
        XCTAssertEqual(draft.pulsHealthProblem?.contains("Heart Rate"), true)
        draft.aggregates.removeLast()
        draft.raw.insert(HealthTypeCatalog.workoutIdentifier)
        XCTAssertEqual(draft.pulsHealthProblem?.contains("Workouts"), true)
        draft.raw = Set(HealthTypeCatalog.all.filter { $0.kind == .quantity }.prefix(31).map(\.identifier))
        XCTAssertEqual(draft.pulsHealthProblem?.contains("30"), true)
    }

    /// A sync reports hundreds of steps within seconds. Reading the status for
    /// each of them kept the main thread busy during it and for a while after.
    func testABurstOfReportsIsReadInFewStepsAndEndsUpToDate() async throws {
        let h = try await makeModel(
            flags: ["onboardingCompleted": true],
            stored: SyncConfiguration(enabledTypes: [steps], serverURL: mine, authToken: "own"))
        await h.model.start()
        let server = h.model.server
        @MainActor final class Redraws {
            var count = 0
            func watch(_ server: ServerModel) {
                withObservationTracking { _ = server.statuses } onChange: {
                    Task { @MainActor in self.count += 1; self.watch(server) }
                }
            }
        }
        let redraws = Redraws()
        redraws.watch(server)
        let reports = 200
        for count in 1...reports {
            await h.engine.store.update(steps) { $0.totalSamplesExported = count }
            // Reports a change, as every step of a sync does.
            await h.engine.finishWake(WakeContext(trigger: .manual))
        }
        let isUpToDate = await eventually { server.totalValues == reports }
        XCTAssertTrue(isUpToDate, "the last report must not be lost")
        XCTAssertLessThan(redraws.count, reports / 4)
    }

    /// "Values sent" and "Uploaded" stood still while the recent samples and
    /// the aggregates went.
    func testTheCountHasRecentSamplesAndAggregates() async throws {
        let daily = AggregateConfig(typeIdentifier: steps, function: .sum, intervalValue: 1, intervalUnit: .day)
        var stored = SyncConfiguration(enabledTypes: [steps], serverURL: mine, authToken: "own")
        stored.aggregates = [daily]
        stored.startDate = Date(timeIntervalSinceNow: -400 * 86_400)
        let h = try await makeModel(flags: ["onboardingCompleted": true], stored: stored)
        await h.model.start()
        let server = h.model.server
        await h.engine.store.recordAggregateUploadWithoutWatermark(configID: daily.id, buckets: 20, bytes: 5)
        await server.refresh()
        XCTAssertEqual(server.totalValues, 20)
        await h.engine.store.recordRecentWindowUpload(
            identifier: steps, newAnchorData: nil, windowStart: Date(), samples: 40, bytes: 50,
            sampleDateRange: nil, duration: 0)
        await server.refresh()
        XCTAssertEqual(server.totalValues, 60)
        XCTAssertEqual(server.totalBytes, 55)
        XCTAssertFalse(server.readsLookBlocked)
    }

    /// Only a server someone's link set up says it: on the person's own, a
    /// refused key is something to repair.
    func testAStoppedLinkSaysSoOnTheFriendsPhone() async throws {
        let refusal = TransportError.serverError(status: 401, body: #"{"error":"unauthorized"}"#).localizedDescription
        for isTheirs in [true, false] {
            var stored = SyncConfiguration(enabledTypes: [heartRate], serverURL: mine, authToken: "own")
            stored.isSetUpByLink = isTheirs
            let h = try await makeModel(flags: ["onboardingCompleted": true], stored: stored)
            await h.engine.store.update(heartRate) { $0.lastError = refusal }
            await h.model.server.load()
            await h.model.server.refresh()
            XCTAssertEqual(h.model.server.isRefused, isTheirs)
        }
    }

    /// A code read on a screen for another kind goes where its link would. As
    /// with a tapped link, that is a question and nothing more.
    func testACodeReadAnywhereInTheAppOpensItsOwnScreen() async throws {
        let h = try await makeModel(
            flags: ["onboardingCompleted": true],
            stored: SyncConfiguration(enabledTypes: [heartRate], serverURL: mine, authToken: "own"))
        await h.model.start()
        let before = h.model.appliedConfig

        try h.model.open(IncomingCode(setupLink(host: "sync.example.test").absoluteString))
        XCTAssertEqual(h.model.setupReview?.serverLabel, "sync.example.test")
        XCTAssertNil(h.model.pairingLinkPrompt)
        try h.model.open(IncomingCode(pairingLink(host: "late.example.test").absoluteString))
        XCTAssertNil(h.model.pairingLinkPrompt, "the first one wins")
        h.model.dismissSetup()

        try h.model.open(IncomingCode(pairingLink(host: "next.example.test").absoluteString))
        XCTAssertEqual(h.model.pairingLinkPrompt, .confirm(payload(host: "next.example.test")))
        XCTAssertNil(h.model.confirmedPairing)
        h.model.dismissPairingLink()

        try h.model.open(IncomingCode("puls://collection?id=\(user)"))
        XCTAssertEqual(h.model.sharing.invitation?.id.uuidString.lowercased(), user)

        XCTAssertEqual(h.model.appliedConfig, before)
        XCTAssertNil(h.model.lastConnectionTest)
    }

    /// For design review: a first setup, and one with everything to say.
    func testSetupLinkReviewScreenshots() async throws {
        let fresh = try await makeModel(pro: false)
        await fresh.model.start()
        let first = try await openSetupLink(fresh, host: "sync.example.test")

        let busy = try await makeModel(
            flags: ["onboardingCompleted": true],
            stored: SyncConfiguration(enabledTypes: [heartRate], serverURL: mine, authToken: "own"))
        await busy.model.start()
        let link = pairingLink(host: "sync.example.test").absoluteString
            .replacingOccurrences(of: "https://sync.example.test", with: "http://192.168.1.20:8080")
        busy.model.handleIncomingURL(try XCTUnwrap(URL(string: link + "&types=\(weight),HKNotAType")))
        let opened = await eventually { busy.model.setupReview != nil }
        XCTAssertTrue(opened)
        let second = try XCTUnwrap(busy.model.setupReview)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let screens: [(String, SetupLinkReview, AppModel, ColorScheme, DynamicTypeSize)] = [
            ("Setup link first", first, fresh.model, .light, .large),
            ("Setup link first dark", first, fresh.model, .dark, .large),
            ("Setup link large text", first, fresh.model, .light, .accessibility2),
            ("Setup link replaces", second, busy.model, .light, .large),
        ]
        for (name, review, model, scheme, size) in screens {
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            let controller = UIHostingController(rootView: SetupLinkReviewView(opened: review)
                .environment(model).dynamicTypeSize(size).preferredColorScheme(scheme))
            window.rootViewController = controller
            window.makeKeyAndVisible()
            controller.view.frame = window.bounds
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(300))
            let attachment = XCTAttachment(image: UIGraphicsImageRenderer(size: window.bounds.size).image { _ in
                controller.view.drawHierarchy(in: controller.view.bounds, afterScreenUpdates: true)
            })
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
            window.isHidden = true
        }
        XCTAssertEqual(busy.model.setupReview, second, "rendering accepts nothing")
    }
}

// MARK: - One-time links

extension AppModelTests {
    private func oneTimeLink(host: String = "sync.example.test", _ rest: String = "") -> URL {
        URL(string: "puls://once?url=https://\(host)&token=t-\(host)&user=5ea4d000-0000-4000-8000-0000000000aa"
            + "&types=HKQuantityTypeIdentifierBodyMass,HKWorkoutTypeIdentifier"
            + "&daily=HKQuantityTypeIdentifierStepCount&workouts=enhanced,routes\(rest)")!
    }

    private func openOneTimeLink(_ h: Harness, _ url: URL? = nil) async throws -> OneTimeReview {
        h.model.handleIncomingURL(url ?? oneTimeLink())
        let opened = await eventually { h.model.oneTime.review != nil }
        XCTAssertTrue(opened)
        return try XCTUnwrap(h.model.oneTime.review)
    }

    /// Someone who only browses is asked too: coming back from a type page
    /// that found data, on their third day.
    func testLeavingATypePageWithDataOffersAReview() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        let store = h.model.explore.store
        let year = Date().addingTimeInterval(-365 * 86_400)
        func profile(_ id: String, complete: Bool = true, samples: Int) -> TypeProfile {
            TypeProfile(typeIdentifier: id, kind: .quantity, computedAt: Date(), timeZoneID: "UTC",
                        rangeStart: year, rangeEnd: Date(), isComplete: complete, sampleCount: samples)
        }
        let ids = [heartRate, steps, "HKQuantityTypeIdentifierBodyMass"]
        try await store.save(profile(ids[0], samples: 5))
        try await store.save(profile(ids[1], samples: 0))
        try await store.save(profile(ids[2], complete: false, samples: 5))
        await h.model.explore.load()
        for id in ids { await store.remove(id) }
        XCTAssertEqual(Set(ids).subtracting(h.model.explore.profiles.keys), [])

        func visit(_ id: String) {
            h.model.exploredType = .type(id)
            XCTAssertNil(h.model.reviews.pending, "opening a page is no pause")
            h.model.exploredType = nil
        }
        for daysAgo in [2.0, 1, 0] {
            h.model.reviews.endSession()
            h.model.reviews.beginSession(now: Date().addingTimeInterval(-daysAgo * 86_400))
            if daysAgo > 0 {
                XCTAssertFalse(h.model.reviews.isEligible(.explore), "not before the third day")
            }
        }
        visit(ids[1])
        XCTAssertNil(h.model.reviews.pending, "an empty type")
        visit(ids[2])
        XCTAssertNil(h.model.reviews.pending, "an unfinished analysis")
        visit(ids[0])
        XCTAssertEqual(h.model.reviews.pending?.source, .explore)
        h.model.exploredType = .type(ids[0])
        XCTAssertNil(h.model.reviews.pending, "the next page cancels it")
    }

    private func send(_ h: Harness) async {
        h.model.oneTime.send { await h.model.requestHealthAccessForExport(selection: $0) }
        let ended = await eventually { !h.model.oneTime.isSending }
        XCTAssertTrue(ended)
    }

    private nonisolated static let received = OneTimeSender.Result(counts: [
        "HKQuantityTypeIdentifierBodyMass": .init(records: 28),
        "HKWorkoutTypeIdentifier": .init(records: 12),
        "HKQuantityTypeIdentifierStepCount": .init(days: 30),
    ])

    /// The point of the whole kind of link: the person's own sync is the same
    /// before, during and after, and the server is not contacted by opening it.
    func testAOneTimeLinkSendsOneCopyAndLeavesTheOwnSyncAlone() async throws {
        let sender = FakeCopySender(.success(Self.received))
        let h = try await makeModel(
            flags: ["onboardingCompleted": true],
            stored: SyncConfiguration(enabledTypes: [heartRate], serverURL: mine, authToken: "own"), sender: sender)
        await h.model.start()
        let applied = await h.engine.store.configuration
        let review = try await openOneTimeLink(h)
        XCTAssertEqual(review.request.serverLabel, "sync.example.test")
        XCTAssertNil(h.model.setupReview)
        XCTAssertNil(h.model.pairingLinkPrompt)
        XCTAssertEqual(sender.tests.withLock { $0 }, 0, "nothing is contacted before Continue")
        XCTAssertTrue(h.model.reviewRequestsBlocked)

        await send(h)

        XCTAssertEqual(h.model.oneTime.phase, .sent(Self.received))
        XCTAssertEqual(sender.dates.withLock { $0 }, [try XCTUnwrap(review.dates(.unrestricted))])
        let asked = await h.access.requests
        XCTAssertEqual(Set(asked.joined()), review.request.selection.exportSelection.readAuthorizationIdentifiers)
        let after = await h.engine.store.configuration
        XCTAssertEqual(after, applied)
        XCTAssertEqual(h.model.appliedConfig, applied)
        XCTAssertNil(h.model.lastConnectionTest)
        XCTAssertEqual(h.model.servers.count, 1)
        let synced = await h.access.syncedTypes
        XCTAssertTrue(synced.isEmpty)

        let copy = try XCTUnwrap(h.model.oneTime.copies.first)
        XCTAssertEqual(copy.server, "sync.example.test")
        XCTAssertTrue(copy.isComplete)
        XCTAssertEqual(copy.types.count, 3)
        let log = await h.engine.eventLog.recent(limit: 100)
        XCTAssertFalse(log.contains { $0.message.contains("t-sync") }, "the token is never logged")

        h.model.oneTime.close()
        XCTAssertNil(h.model.oneTime.review)
        let discarded = await eventually { sender.discards.withLock { $0 } == 1 }
        XCTAssertTrue(discarded)

        let again = try await openOneTimeLink(h)
        XCTAssertNotNil(again.lastSent, "a second tap says a copy was sent before")
        h.model.oneTime.close()
        h.model.oneTime.removeCopy(copy.id)
        XCTAssertTrue(h.model.oneTime.copies.isEmpty)
    }

    func testTheFirstLinkWinsAcrossKinds() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        let first = try await openOneTimeLink(h)
        h.model.handleIncomingURL(oneTimeLink(host: "second.example.test"))
        h.model.handleIncomingURL(setupLink(host: "second.example.test"))
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(h.model.oneTime.review, first)
        XCTAssertNil(h.model.setupReview)
        XCTAssertThrowsError(try h.model.open(IncomingCode(oneTimeLink().absoluteString)))
        h.model.oneTime.close()

        _ = try await openSetupLink(h, host: "sync.example.test")
        h.model.handleIncomingURL(oneTimeLink())
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(h.model.oneTime.review)
    }

    func testAScannedOrPastedOneTimeLinkOpensItsReview() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        let page = oneTimeLink().absoluteString
            .replacingOccurrences(of: "puls://once?", with: "https://pulshealth.com/once/#")
        try h.model.open(IncomingCode(page))
        XCTAssertEqual(h.model.oneTime.review?.request.serverLabel, "sync.example.test")
    }

    func testABrokenOneTimeLinkSaysSo() async throws {
        let h = try await makeModel(flags: ["onboardingCompleted": true])
        await h.model.start()
        h.model.handleIncomingURL(oneTimeLink("&from=soon"))
        let prompted = await eventually { h.model.pairingLinkPrompt != nil }
        XCTAssertTrue(prompted)
        XCTAssertEqual(
            h.model.pairingLinkPrompt,
            .rejected(OneTimeLink.Failure.incomplete.localizedDescription))
        XCTAssertNil(h.model.oneTime.review)
    }

    /// It sends during the first run, and is not a setup: the flow stays.
    func testAOneTimeLinkDoesNotEndTheFirstRun() async throws {
        let sender = FakeCopySender(.success(Self.received))
        let h = try await makeModel(pro: false, sender: sender)
        await h.model.start()
        let review = try await openOneTimeLink(h, oneTimeLink("&from=2020-01-01"))
        await send(h)
        XCTAssertEqual(h.model.oneTime.phase, .sent(Self.received))
        XCTAssertTrue(h.model.showsOnboarding)
        XCTAssertFalse(h.defaults.bool(forKey: "authorizationRequested"))
        XCTAssertEqual(sender.dates.withLock { $0 }, [try XCTUnwrap(review.dates(.free))], "Free's thirty days")
    }

    func testAServerThatTurnsTheLinkDownGetsNothing() async throws {
        let sender = FakeCopySender(connection: .tokenRejected)
        let h = try await makeModel(flags: ["onboardingCompleted": true], sender: sender)
        await h.model.start()
        _ = try await openOneTimeLink(h)
        await send(h)
        XCTAssertEqual(h.model.oneTime.phase, .reviewing)
        XCTAssertEqual(h.model.oneTime.problem, SetupLinkReview.problem(for: .tokenRejected))
        XCTAssertEqual(sender.sends.withLock { $0 }, 0)
        let asked = await h.access.requests
        XCTAssertTrue(asked.isEmpty, "no permission sheet for a link that does not work")
        XCTAssertTrue(h.model.oneTime.copies.isEmpty)
    }

    /// A broken connection keeps the place: Continue goes on with the same
    /// sender. A changed choice starts another copy.
    func testAnInterruptedCopyContinuesAndIsListedAsPartial() async throws {
        let sender = FakeCopySender(
            .failure(TransportError.serverError(status: 503, body: "")), acknowledged: Self.received.counts)
        let h = try await makeModel(flags: ["onboardingCompleted": true], sender: sender)
        await h.model.start()
        _ = try await openOneTimeLink(h)
        await send(h)
        XCTAssertEqual(h.model.oneTime.phase, .reviewing)
        XCTAssertEqual(h.model.oneTime.problem?.contains("send the rest"), true)
        XCTAssertEqual(h.model.oneTime.copies.map(\.isComplete), [false])

        sender.answer.withLock { $0 = .success(Self.received) }
        await send(h)
        XCTAssertEqual(sender.dates.withLock { $0.count }, 1, "the same copy")
        XCTAssertEqual(h.model.oneTime.copies.map(\.isComplete), [true])

        h.model.oneTime.close()
        _ = try await openOneTimeLink(h)
        h.model.oneTime.edit { $0.includesRoutes = false }
        await send(h)
        XCTAssertEqual(sender.dates.withLock { $0.count }, 2)
        XCTAssertEqual(h.model.oneTime.copies.count, 2)
    }

    func testStopEndsTheCopyWithoutAnError() async throws {
        let sender = FakeCopySender(.failure(CancellationError()), waits: true)
        let h = try await makeModel(flags: ["onboardingCompleted": true], sender: sender)
        await h.model.start()
        _ = try await openOneTimeLink(h)
        h.model.oneTime.send { _ in }
        let started = await eventually { sender.sends.withLock { $0 } == 1 }
        XCTAssertTrue(started)
        h.model.oneTime.close()
        XCTAssertNotNil(h.model.oneTime.review, "it cannot be closed while it sends")
        h.model.oneTime.stop()
        let ended = await eventually { !h.model.oneTime.isSending }
        XCTAssertTrue(ended)
        XCTAssertEqual(h.model.oneTime.problem, "Stopped. Nothing was sent.")
    }

    /// Denied access and no data look the same to an app, so it says both.
    func testNothingToSendIsNotCalledSent() async throws {
        let h = try await makeModel(
            flags: ["onboardingCompleted": true], sender: FakeCopySender(.success(.init(counts: [:]))))
        await h.model.start()
        _ = try await openOneTimeLink(h)
        await send(h)
        XCTAssertEqual(h.model.oneTime.phase, .reviewing)
        XCTAssertEqual(h.model.oneTime.problem?.hasPrefix("Nothing was sent"), true)
        XCTAssertTrue(h.model.oneTime.copies.isEmpty)
    }

    /// For design review.
    func testOneTimeLinkScreenshots() async throws {
        let sender = FakeCopySender(.success(Self.received), waits: true)
        let h = try await makeModel(flags: ["onboardingCompleted": true], pro: false, sender: sender)
        await h.model.start()
        let review = try await openOneTimeLink(h)
        let screen = OneTimeLinkView(opened: review).environment(h.model)
        try await capture(screen, as: "One-time link")
        try await capture(screen, as: "One-time link tall", height: 1300)
        try await capture(screen, as: "One-time link tall dark", height: 1300, scheme: .dark)
        try await capture(
            NavigationStack { Color.clear.linkPrivacyDetails(isPresented: .constant(true), notes: review.privacyNotes) },
            as: "One-time link privacy details")
        try await capture(screen, as: "One-time link large text", size: .accessibility2)
        h.model.oneTime.send { _ in }
        let started = await eventually { sender.sends.withLock { $0 } == 1 }
        XCTAssertTrue(started)
        sender.report(1_240)
        try await capture(screen, as: "One-time link sending")
        sender.waits.withLock { $0 = false }
        let ended = await eventually { !h.model.oneTime.isSending }
        XCTAssertTrue(ended)
        try await capture(screen, as: "One-time link sent")
        h.model.oneTime.close()

        let older = try await openOneTimeLink(h, oneTimeLink("&from=2020-01-01"))
        try await capture(OneTimeLinkView(opened: older).environment(h.model), as: "One-time link older", height: 1300)
        sender.answer.withLock {
            $0 = .success(.init(
                counts: ["HKQuantityTypeIdentifierBodyMass": .init(records: 28)],
                issues: [ExportIssue(type: "HKWorkoutTypeIdentifier", message: "Health access was not granted")]))
        }
        await send(h)
        try await capture(OneTimeLinkView(opened: older).environment(h.model), as: "One-time link sent in part", height: 1000)
        h.model.oneTime.close()
        try await capture(
            NavigationStack { ConnectionsView(path: .constant([]), history: true) }.environment(h.model),
            as: "Connection history")
    }

    private func capture(
        _ view: some View, as name: String, height: CGFloat = 852,
        scheme: ColorScheme = .light, size: DynamicTypeSize = .large
    ) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 393, height: height)
        let controller = UIHostingController(rootView: view.dynamicTypeSize(size).preferredColorScheme(scheme))
        window.rootViewController = controller
        window.makeKeyAndVisible()
        controller.view.frame = window.bounds
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        let attachment = XCTAttachment(image: UIGraphicsImageRenderer(size: window.bounds.size).image { _ in
            controller.view.drawHierarchy(in: controller.view.bounds, afterScreenUpdates: true)
        })
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        window.isHidden = true
    }
}

/// Stands in for `OneTimeSender`: no HealthKit, no socket.
private final class FakeCopySender: CopySending {
    let connection: ConnectionTestResult
    let acknowledged: [String: OneTimeSender.Count]
    let answer: OSAllocatedUnfairLock<Result<OneTimeSender.Result, any Error>>
    let waits: OSAllocatedUnfairLock<Bool>
    let dates = OSAllocatedUnfairLock<[Range<Date>]>(initialState: [])
    let tests = OSAllocatedUnfairLock(initialState: 0)
    let sends = OSAllocatedUnfairLock(initialState: 0)
    let discards = OSAllocatedUnfairLock(initialState: 0)
    private let progress = OSAllocatedUnfairLock<(@Sendable (Int) -> Void)?>(initialState: nil)

    init(
        _ answer: Result<OneTimeSender.Result, any Error> = .failure(CancellationError()),
        connection: ConnectionTestResult = .okNoCapabilities,
        acknowledged: [String: OneTimeSender.Count] = [:], waits: Bool = false
    ) {
        self.connection = connection
        self.acknowledged = acknowledged
        self.answer = OSAllocatedUnfairLock(initialState: answer)
        self.waits = OSAllocatedUnfairLock(initialState: waits)
    }

    var counts: [String: OneTimeSender.Count] { get async { acknowledged } }

    func testConnection() async -> ConnectionTestResult {
        tests.withLock { $0 += 1 }
        return connection
    }

    func send(progress: (@Sendable (Int) -> Void)?) async throws -> OneTimeSender.Result {
        self.progress.withLock { $0 = progress }
        sends.withLock { $0 += 1 }
        while waits.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(20)) }
        return try answer.withLock { $0 }.get()
    }

    func report(_ count: Int) { progress.withLock { $0 }?(count) }
    func discard() async { discards.withLock { $0 += 1 } }
}

/// A server that knows no such token.
private final class UnauthorizedTestProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private final class CapabilityTestProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"protocolVersions":[1],"features":["stats","digest","uuids"]}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// Pauses both phases independently without sleeps, real sockets or DNS.
private final class PausedConnectionTestProtocol: URLProtocol, @unchecked Sendable {
    actor Gate {
        private var seen: Set<String> = []
        private var released: Set<String> = []
        private var pending: [String: CheckedContinuation<Void, Never>] = [:]

        func reset() {
            seen = []
            released = []
        }
        func hasSeen(_ method: String) -> Bool { seen.contains(method) }
        func wait(_ method: String) async {
            seen.insert(method)
            guard !released.contains(method) else { return }
            await withCheckedContinuation { pending[method] = $0 }
        }
        func release(_ method: String) {
            released.insert(method)
            pending.removeValue(forKey: method)?.resume()
        }
    }
    static let gate = Gate()
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let method = request.httpMethod ?? "GET"
        Task { @Sendable [self, method] in
            await Self.gate.wait(method)
            let response = HTTPURLResponse(
                url: request.url!, statusCode: method == "GET" ? 404 : 204,
                httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {}
}

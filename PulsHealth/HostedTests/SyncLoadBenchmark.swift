import SwiftUI
import UserNotifications
import XCTest
@testable import PulsHealth
@testable import PulsHealthSync

/// Not for merging: how much of the main thread the status screens take while a
/// sync reports its progress. The state is made up, the size of a phone that
/// sends every type and has been syncing for months.
@MainActor
final class SyncLoadBenchmark: XCTestCase {
    struct NoCapabilities: ServerCapabilitiesReading {
        func serverCapabilities() async throws -> ServerCapabilities { throw TransportError.notConfigured }
    }

    final class QuietReminders: ReminderCenter {
        func status() async -> UNAuthorizationStatus { .authorized }
        func authorize(quietly: Bool) async {}
        func replace(with notices: [ReminderNotice], keepingShown: Bool) async {}
    }

    final class Frames: NSObject {
        var last: CFTimeInterval?
        var worst: CFTimeInterval = 0
        var late: CFTimeInterval = 0
        var count = 0
        @objc func tick(_ link: CADisplayLink) {
            let now = CACurrentMediaTime()
            if let last {
                count += 1
                worst = max(worst, now - last)
                if now - last > 0.034 { late += now - last - 0.0167 }
            }
            last = now
        }
    }

    static func mainCPU() -> Double {
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9
    }

    private func makeModel() async throws -> AppModel {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("puls-load-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let types = HealthTypeCatalog.all.map(\.identifier)
        let aggregates = HealthTypeCatalog.all.filter { $0.kind == .quantity }.compactMap { type in
            HealthTypeCatalog.allowedAggregateFunctions(for: type.identifier).first.map {
                AggregateConfig(typeIdentifier: type.identifier, function: $0)
            }
        }
        var config = SyncConfiguration(
            enabledTypes: Set(types), serverURL: URL(string: "https://mine.example.test")!, authToken: "own",
            userID: "5ea4d000-0000-4000-8000-0000000000aa")
        config.aggregates = aggregates
        let tokens = InMemoryTokenStore(token: "own")
        let store = SyncStateStore(directory: dir, tokenStore: tokens)
        await store.setConfiguration(config)
        for id in types {
            await store.update(id) {
                $0.backfillComplete = true; $0.anchorData = Data([1]); $0.lastSyncAt = Date(); $0.totalSamplesExported = 1_000
            }
        }
        for aggregate in aggregates {
            await store.updateAggregate(aggregate.id) { $0.computedThrough = Date(); $0.lastComputedAt = Date() }
        }
        await store.persistNow()
        let wakes = (0..<1_500).map { index in
            var record = WakeRecord(
                context: WakeContext(trigger: .observer, startedAt: Date(timeIntervalSinceNow: Double(index - 1_500) * 3_600)),
                detail: "12 type(s)", gapSinceLastWake: 3_600, lowPowerMode: false, thermalState: "nominal")
            record.outcome = .completed; record.endedAt = record.startedAt.addingTimeInterval(20)
            record.batches = 40; record.samples = 900; record.bytes = 400_000; record.types = Array(types.prefix(100))
            return record
        }
        try JSONEncoder.puls.encode(wakes).write(to: dir.appendingPathComponent("wake-log.json"))
        let engine = HealthSyncEngine(
            store: SyncStateStore(directory: dir, tokenStore: tokens),
            eventLog: SyncEventLog(directory: dir), wakeLog: WakeLog(directory: dir))
        let suite = "SyncLoad-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.set(true, forKey: "onboardingCompleted")
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(
            engine: engine,
            scheduler: BackgroundSyncScheduler(
                engine: engine, catchupTaskIdentifier: "org.example.load.catchup",
                backfillTaskIdentifier: "org.example.load.backfill"),
            storage: ServerStorage(directory: dir.appendingPathComponent("servers", isDirectory: true), tokenStore: tokens),
            defaults: defaults, healthAccess: AppModelTests.FakeHealthAccess(), capabilitiesReader: NoCapabilities(),
            subscriptions: SubscriptionStore(entitlementReader: { true }, productReader: { [] }),
            reminders: ReminderModel(center: QuietReminders(), defaults: defaults))
        await model.start()
        model.reminders.update(memberships: [])
        return model
    }

    /// `count` reports, `gap` apart, each about one aggregate and one type.
    private func run(_ name: String, count: Int, gap: Duration, screen: (AppModel) -> AnyView?) async throws {
        let model = try await makeModel()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: screen(model) ?? AnyView(Color.white))
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(3))

        let frames = Frames()
        let link = CADisplayLink(target: frames, selector: #selector(Frames.tick))
        link.add(to: .main, forMode: .common)
        try await Task.sleep(for: .milliseconds(200))
        frames.worst = 0; frames.late = 0; frames.count = 0
        let idle = Self.mainCPU()
        let engine = model.engine
        let types = Array(model.appliedConfig.enabledTypes.sorted()), aggregates = model.appliedConfig.aggregates.map(\.id)
        let began = ContinuousClock.now
        let sender = Task.detached {
            for index in 0..<count {
                await engine.store.update(types[index % types.count]) { $0.totalSamplesExported += 1; $0.lastSyncAt = Date() }
                await engine.store.updateAggregate(aggregates[index % aggregates.count]) { $0.lastComputedAt = Date() }
                await engine.notifyChanged()
                try? await Task.sleep(for: gap)
            }
            return ContinuousClock.now
        }
        let sent = await sender.value
        // Until the main thread has nothing left to do.
        var ended = ContinuousClock.now
        while true {
            let before = Self.mainCPU()
            try await Task.sleep(for: .milliseconds(200))
            if Self.mainCPU() - before < 0.02 { break }
            ended = .now
        }
        let cpu = Self.mainCPU() - idle
        link.invalidate()
        window.isHidden = true
        window.rootViewController = nil
        func ms(_ duration: Duration) -> Int { Int(duration / .milliseconds(1)) }
        print("BENCH \(name): \(count) reports in \(ms(sent - began)) ms, main thread \(Int(cpu * 1_000)) ms = "
            + "\(String(format: "%.1f", cpu * 1_000 / Double(count))) ms a report, busy for \(ms(ended - sent)) ms after the last, "
            + "worst frame \(Int(frames.worst * 1_000)) ms, late in all \(Int(frames.late * 1_000)) ms, \(frames.count) frames")
    }

    private func screens(_ name: String, count: Int, gap: Duration) async throws {
        try await run("\(name) no screen", count: count, gap: gap) { _ in nil }
        try await run("\(name) whole app on Explore", count: count, gap: gap) { AnyView(RootView().environment($0)) }
        try await run("\(name) Connections list", count: count, gap: gap) { model in
            AnyView(NavigationStack { ConnectionsView(path: .constant([])) }.environment(model))
        }
        try await run("\(name) server page", count: count, gap: gap) { model in
            AnyView(NavigationStack { SyncView(path: .constant([])) }.environment(model))
        }
    }

    func testFast() async throws { try await screens("5 ms apart,", count: 400, gap: .milliseconds(5)) }
    func testSteady() async throws { try await screens("50 ms apart,", count: 200, gap: .milliseconds(50)) }
}

import Foundation
import Testing
@testable import PulsHealthSync

@Suite struct SyncAccessPolicyTests {
    @Test func fiveTypesCountsRawAndAggregatesOnce() {
        var config = SyncConfiguration()
        config.enabledTypes = ["a", "b", "c", "d", "e"]
        config.aggregates = [AggregateConfig(typeIdentifier: "a", function: .sum)]
        #expect(SyncAccessPolicy.free.allows(config))
        config.enabledTypes.insert("f")
        #expect(!SyncAccessPolicy.free.allows(config))
        #expect(SyncAccessPolicy.unrestricted.allows(config))
    }

    @Test func theLimitIsForAllServersTogether() {
        var policy = SyncAccessPolicy.free
        policy.typesElsewhere = ["a", "b", "c"]
        var config = SyncConfiguration()
        // A type that goes to two servers counts once.
        config.enabledTypes = ["a", "d", "e"]
        #expect(policy.allows(config))
        config.enabledTypes.insert("f")
        #expect(!policy.allows(config))
        #expect(policy.typesOverLimit(["d", "e", "f", "g"]) == 2)
        #expect(SyncAccessPolicy(typesElsewhere: policy.typesElsewhere).allows(config))
    }

    @Test func disabledAggregatesDoNotCountButAggregateOnlyTypesDo() {
        var config = SyncConfiguration()
        config.enabledTypes = ["a", "b", "c", "d", "e"]
        var aggregate = AggregateConfig(typeIdentifier: "f", function: .sum)
        aggregate.enabled = false
        config.aggregates = [aggregate]
        #expect(SyncAccessPolicy.free.allows(config))
        config.aggregates[0].enabled = true
        #expect(!SyncAccessPolicy.free.allows(config))
    }

    @Test func staleRecordedHealthLimitCannotWidenFreeHistory() throws {
        let now = Date()
        let old = now.addingTimeInterval(-90 * 86_400)
        let boundary = try #require(SyncAccessPolicy.free.earliestDate(now: now))
        #expect(SyncAccessPolicy.free.limitingRecordedDate(old, now: now) == boundary)
        #expect(SyncAccessPolicy.free.limitingRecordedDate(nil, now: now) == nil)
        let newer = now.addingTimeInterval(-86_400)
        #expect(SyncAccessPolicy.free.limitingRecordedDate(newer, now: now) == newer)
        #expect(SyncAccessPolicy.unrestricted.limitingRecordedDate(old, now: now) == old)
    }

    /// A 31-day month started before the 30 days a free plan covers, so it was
    /// never sent. The last finished one is; what came before still is not.
    @Test func freeHistoryReachesTheLastFinishedMonth() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        func date(_ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
        }
        func first(_ unit: AggregateIntervalUnit, _ policy: SyncAccessPolicy, now: Date) -> Date? {
            let bucketing = AggregateBucketing(anchor: date(1, 1), intervalValue: 1, intervalUnit: unit, calendar: calendar)
            let limit = policy.earliestDate(
                reaching: bucketing.lastFinishedStart(now: now, settleDelay: 0), now: now, calendar: calendar)
            return ReadableHistory.clampAggregateWindow(
                (date(1, 1), bucketing.floorBoundary(now)), readableSince: limit, bucketing: bucketing)?.from
        }
        #expect(first(.month, .free, now: date(11, 20, 9)) == date(10, 1))
        #expect(first(.month, .free, now: date(12, 1, 9)) == date(11, 1))
        #expect(first(.month, .unrestricted, now: date(11, 20, 9)) == date(1, 1))
        #expect(first(.day, .free, now: date(11, 20, 9)) == date(10, 21), "days keep the 30")
        #expect(first(.week, .free, now: date(11, 20, 9)) == date(10, 22), "weeks counted from a Thursday")
        let started = AggregateBucketing(anchor: date(11, 1), intervalValue: 1, intervalUnit: .month, calendar: calendar)
        #expect(started.lastFinishedStart(now: date(11, 20), settleDelay: 0) == nil)
        #expect(started.lastFinishedStart(now: date(12, 1), settleDelay: 3_600) == nil)
        #expect(started.lastFinishedStart(now: date(12, 1), settleDelay: 0) == date(11, 1))
    }

    @Test func engineChecksLivePolicyWithoutDroppingSavedTypes() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = SyncStateStore(directory: directory, tokenStore: InMemoryTokenStore())
        var config = SyncConfiguration()
        config.enabledTypes = ["a", "b", "c", "d", "e", "f"]
        await store.setConfiguration(config)
        let engine = HealthSyncEngine(store: store, eventLog: SyncEventLog(directory: directory),
            wakeLog: WakeLog(directory: directory), accessPolicy: { .free })
        #expect(await !engine.allowsSync())
        #expect(await store.configuration.enabledTypes.count == 6)
        // A run let through before the plan went missing reads on unclamped.
        #expect(await engine.limitedSyncStart(.distantPast) == .distantPast)
        #expect(await engine.syncReadableDates([:], for: ["a"]).isEmpty)
        do {
            _ = try await engine.reconcile(type: "a")
            Issue.record("Over-limit reconciliation must stop before HealthKit or transport work")
        } catch SyncError.accessRestricted {}
        #expect(!(await engine.isSyncing("a")))
        #expect(await store.configuration.enabledTypes.count == 6)
        config.enabledTypes.remove("f")
        await store.setConfiguration(config)
        #expect(await engine.allowsSync(types: ["a"]))
        #expect(await !engine.allowsSync(types: ["f"]))
        let old = Date().addingTimeInterval(-90 * 86_400)
        #expect(await engine.limitedSyncStart(old) > old)
        let dates = await engine.syncReadableDates([:], for: ["a"])
        #expect(dates["a"] != nil)
    }

    /// A launch in which the App Store has not reported Pro sends nothing. It
    /// must not leave a 30-day limit behind either: Pro coming back would then
    /// look like wider access and send every type's whole history again.
    @Test func aPausedSelectionKeepsNoHistoryLimit() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let types = HealthTypeCatalog.all.filter { $0.sampleType != nil }.map(\.identifier).sorted().prefix(6)
        let store = SyncStateStore(directory: directory, tokenStore: InMemoryTokenStore())
        var config = SyncConfiguration()
        config.enabledTypes = Set(types)
        config.startDate = .distantPast
        await store.setConfiguration(config)
        let engine = HealthSyncEngine(store: store, eventLog: SyncEventLog(directory: directory),
            wakeLog: WakeLog(directory: directory), accessPolicy: { .free })
        // HealthKit's own answer, "no limit", is given here: the package's test
        // runner has no HealthKit entitlement to ask it with.
        _ = await engine.noteReadableHistory([:], policy: .free, config: config)
        for type in types { #expect(await store.state(for: type).readableSince == nil) }

        // Within the plan the 30 days do apply, and are noted.
        config.enabledTypes.remove(types[types.startIndex])
        await store.setConfiguration(config)
        _ = await engine.noteReadableHistory([:], policy: .free, config: config)
        for type in config.enabledTypes { #expect(await store.state(for: type).readableSince != nil) }
    }

    @Test func freeHistoryIsRecentThirtyCalendarDaysAcrossDST() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let now = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 15)))
        let boundary = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 16)))
        #expect(SyncAccessPolicy.free.earliestDate(now: now, calendar: calendar) == boundary)
        #expect(SyncAccessPolicy.free.allowsExport(start: boundary, now: now, calendar: calendar))
        #expect(!SyncAccessPolicy.free.allowsExport(start: boundary.addingTimeInterval(-1), now: now, calendar: calendar))
        #expect(!SyncAccessPolicy.free.allowsExport(start: nil, now: now, calendar: calendar))
        #expect(SyncAccessPolicy.unrestricted.allowsExport(start: nil, now: now, calendar: calendar))
    }
}

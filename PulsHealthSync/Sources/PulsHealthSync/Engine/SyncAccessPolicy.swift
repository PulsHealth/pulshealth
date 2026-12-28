import Foundation

/// Optional app-level limits. The standalone sync package is unrestricted by
/// default; an embedding app can supply its current access at each sync entry.
public struct SyncAccessPolicy: Sendable, Equatable {
    public var maximumTypes: Int?
    public var historyDays: Int?
    /// What the person's other servers send. `maximumTypes` is for all of them
    /// together, and a type that goes to two servers counts once.
    public var typesElsewhere: Set<String>

    public init(maximumTypes: Int? = nil, historyDays: Int? = nil, typesElsewhere: Set<String> = []) {
        self.maximumTypes = maximumTypes
        self.historyDays = historyDays
        self.typesElsewhere = typesElsewhere
    }

    public static let unrestricted = SyncAccessPolicy()
    public static let free = SyncAccessPolicy(maximumTypes: 5, historyDays: 30)

    public func earliestDate(now: Date = Date(), calendar: Calendar = .current) -> Date? {
        historyDays.flatMap { calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: now)) }
    }

    /// Keep an unknown HealthKit limit unknown. A known fallback must still
    /// respect today's app limit if Apple cannot refresh its history answer.
    func limitingRecordedDate(
        _ recorded: Date?, lastPeriodStart: Date? = nil, now: Date = Date(), calendar: Calendar = .current
    ) -> Date? {
        guard let recorded else { return nil }
        return max(recorded, earliestDate(reaching: lastPeriodStart, now: now, calendar: calendar) ?? recorded)
    }

    /// The earliest date an aggregate may read from, given where its last
    /// finished period starts. A month can be longer than the days a plan
    /// covers, and then none would ever be read whole and nothing sent.
    func earliestDate(
        reaching lastPeriodStart: Date?, now: Date = Date(), calendar: Calendar = .current
    ) -> Date? {
        earliestDate(now: now, calendar: calendar).map { min($0, lastPeriodStart ?? $0) }
    }

    public func allows(_ configuration: SyncConfiguration) -> Bool {
        typesOverLimit(configuration.observedTypeIdentifiers) == 0
    }

    /// How many types sending `types` to one server is over the limit.
    public func typesOverLimit(_ types: Set<String>) -> Int {
        maximumTypes.map { max(0, types.union(typesElsewhere).count - $0) } ?? 0
    }

    public func allowsExport(start: Date?, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard let earliest = earliestDate(now: now, calendar: calendar) else { return true }
        return start.map { $0 >= earliest } ?? false
    }
}

extension HealthSyncEngine {
    /// Does not remove types or rewrite the person's saved configuration. A
    /// selection over the limit pauses in full until it is edited or upgraded.
    func allowsSync(types: Set<String> = []) async -> Bool {
        let policy = await accessPolicy()
        let config = await store.configuration
        guard !config.isPaused else { return false }
        let allowed = policy.allows(config)
            && (policy.maximumTypes == nil || types.isSubset(of: config.observedTypeIdentifiers))
        if !allowed {
            await eventLog.log(.info, "Sync paused: the selection exceeds the current plan. Choose up to 5 health data types or upgrade to PulsHealth Pro.")
        }
        return allowed
    }

    /// The limit for what a run already let through by `allowsSync` reads. The
    /// App Store can fail to report a plan for a moment in the middle of one.
    /// Its 30 days must not apply then: older samples would be left behind an
    /// anchor, and the date noted would start whole series over later.
    func policyWithinRun() async -> SyncAccessPolicy {
        let policy = await accessPolicy()
        return policy.allows(await store.configuration) ? policy : .unrestricted
    }

    func limitedSyncStart(_ start: Date) async -> Date {
        let policy = await policyWithinRun()
        return max(start, policy.earliestDate() ?? start)
    }

    /// Combine app access with HealthKit access only for sync. Explore still
    /// receives HealthKit's own dates, without the app's subscription limit.
    func syncReadableDates(
        _ healthDates: [String: Date], for identifiers: Set<String>, lastPeriodStart: Date? = nil
    ) async -> [String: Date] {
        guard let earliest = await policyWithinRun().earliestDate(reaching: lastPeriodStart) else { return healthDates }
        var dates = healthDates
        for id in identifiers { dates[id] = max(dates[id] ?? earliest, earliest) }
        return dates
    }
}

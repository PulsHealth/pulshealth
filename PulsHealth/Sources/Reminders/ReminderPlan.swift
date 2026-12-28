import Foundation
import PulsHealthSync

/// A connection that should be getting data, and since when it has had none.
struct ReminderSource: Equatable, Sendable {
    enum Reason: Equatable, Sendable {
        /// Nothing left this iPhone: the app was closed, or the iPhone was off.
        case quiet
        /// One of the person's own servers turned some of it down.
        case refused
        /// Items have no readings, or none any more. iOS does not say why.
        case healthAccess
    }

    var id: UUID
    /// Nil for a study, which a locked screen should not name.
    var name: String?
    var isMembership = false
    var policy: ReminderPolicy
    var since: Date
    var reason = Reason.quiet
    /// No reminder after this: the connection is over then.
    var until: Date?
}

/// One notification, set ahead of time.
struct ReminderNotice: Equatable, Sendable {
    var date: Date
    var title: String
    var body: String
    /// The only connection it is about, if it is about one.
    var connection: UUID?
    var isMembership = false
}

/// When to remind whom. Every sync that works moves a connection's `since`, and
/// with it every notification set for it, so one is only ever seen when nothing
/// has worked for that long. That also covers an app that iOS no longer starts.
enum ReminderPlan {
    static let hour = 10
    /// A connection that repeats does so this many times, then stays silent.
    static let repeats = 4
    /// iOS keeps the 64 soonest and drops the rest without a word.
    static let limit = 40

    static func notices(
        for sources: [ReminderSource], now: Date = Date(), calendar: Calendar = .current
    ) -> [ReminderNotice] {
        var due: [Date: [ReminderSource]] = [:]
        for source in sources {
            // One in the past was shown already. It must not come again.
            for date in dates(for: source, calendar: calendar) where date > now {
                due[date, default: []].append(source)
            }
        }
        return due.sorted { $0.key < $1.key }.prefix(limit).map { date, sources in notice(sources, at: date) }
    }

    /// Whether a reminder came due for one that still gets nothing.
    static func isOverdue(_ sources: [ReminderSource], now: Date = Date(), calendar: Calendar = .current) -> Bool {
        sources.contains { dates(for: $0, calendar: calendar).contains { $0 <= now } }
    }

    static func dates(for source: ReminderSource, calendar: Calendar) -> [Date] {
        guard let days = source.policy.afterDays,
              let limit = calendar.date(byAdding: .day, value: days, to: source.since),
              let first = calendar.nextDate(
                after: limit, matching: DateComponents(hour: hour, minute: 0), matchingPolicy: .nextTime)
        else { return [] }
        var dates = [first]
        if let step = source.policy.repeatDays {
            dates += (1...repeats).compactMap { calendar.date(byAdding: .day, value: $0 * step, to: first) }
        }
        return dates.filter { date in source.until.map { date < $0 } ?? true }
    }

    private static func notice(_ sources: [ReminderSource], at date: Date) -> ReminderNotice {
        guard sources.count == 1, let source = sources.first else {
            return ReminderNotice(
                date: date, title: String(localized: "\(sources.count) connections stopped getting data", comment: "Title of a notification"),
                body: String(localized: "Open \(AppName.current) to catch up.", comment: "Notification. %@ is the name of this app"))
        }
        let day = source.since.formatted(.dateTime.month(.wide).day())
        let title: String, body: String
        if source.isMembership {
            title = source.name.map { String(localized: "\($0) isn’t getting your data", comment: "Title of a notification; %@ is the name of a business") }
                ?? String(localized: "A study isn’t getting your data", comment: "Title of a notification")
            body = source.reason == .healthAccess
                ? String(localized: "Open \(AppName.current) to check Health access.", comment: "Notification. %@ is the name of this app")
                : String(localized: "Open \(AppName.current) to send it.", comment: "Notification: to send your data. %@ is the name of this app")
        } else if source.reason == .refused {
            title = source.name.map { String(localized: "\($0) needs a look", comment: "Title of a notification; %@ is the name of a server") }
                ?? String(localized: "Your server needs a look", comment: "Title of a notification")
            body = String(localized: "Some data hasn’t arrived since \(day). Open \(AppName.current) to see why.", comment: "Notification: a date such as “March 3”, then the name of this app")
        } else {
            title = source.name.map { String(localized: "\($0) stopped getting data", comment: "Title of a notification; %@ is the name of a server") }
                ?? String(localized: "Your server stopped getting data", comment: "Title of a notification")
            body = String(localized: "Nothing since \(day). Open \(AppName.current) to catch up.", comment: "Notification: a date such as “March 3”, then the name of this app")
        }
        return ReminderNotice(
            date: date, title: title, body: body, connection: source.id, isMembership: source.isMembership)
    }
}

// MARK: - What the app's connections say

extension ReminderSource {
    /// What one type of a server's data last did.
    struct TypeRecord: Equatable, Sendable {
        var lastSync: Date?
        /// Set while its last try failed.
        var failedAt: Date?
        /// The server turned it down in a way no retry changes.
        var isRefused = false
    }

    /// One of the person's own servers, or nil when nothing was ever sent there.
    /// - Parameter isPulsHealth: the PulsHealth server. While it is failing for
    ///   everyone, nobody who uses it can fix that, so it reminds nobody.
    static func server(
        id: UUID, name: String, isPulsHealth: Bool, policy: ReminderPolicy, types: [TypeRecord]
    ) -> ReminderSource? {
        guard let newest = types.compactMap(\.lastSync).max() else { return nil }
        var source = ReminderSource(id: id, name: name, policy: policy, since: newest)
        let failing = types.filter { $0.failedAt != nil && $0.lastSync != nil }
        if isPulsHealth, !failing.isEmpty, !failing.contains(where: \.isRefused) {
            source.since = max(newest, failing.compactMap(\.failedAt).max() ?? newest)
        } else if let stuck = failing.compactMap(\.lastSync).max(), stuck < newest {
            // The types with nothing new still count as synced, so the newest
            // date alone would hide a server that refuses all the others.
            source.since = stuck
            source.reason = .refused
        }
        return source
    }

    /// A business, study or team, or nil when it is not to get anything now.
    static func membership(_ record: MemberRecord, isOverPlan: Bool) -> ReminderSource? {
        guard !record.isOver, !record.isPausedByPerson, !record.isPausedByBusiness, !record.isWaiting, !isOverPlan,
              !record.invitation.isOnce else { return nil }
        let sent = record.sent.values.max()
        var source = ReminderSource(
            id: record.id, name: record.invitation.collection.ethicsRef == nil ? record.business : nil,
            isMembership: true, policy: record.connection.reminders,
            // A check-in counts too: when only the business's own server is
            // failing, the business hears of it and its members do not.
            since: max(sent ?? record.joinedAt, record.lastCheckIn ?? record.joinedAt), until: record.connection.endsAt)
        if sent == nil, record.hasCaughtUp, record.serverError == nil {
            // Everything was read and there was nothing: Health access was
            // probably refused, and only the person can change that.
            source.since = record.joinedAt
            source.reason = .healthAccess
        } else if let silentSince = record.silentSince, silentSince < source.since {
            source.since = silentSince
            source.reason = .healthAccess
        }
        return source
    }
}

import CryptoKit
import Foundation

/// Everything this iPhone keeps about one connection to a business, except the
/// two tokens, which are in the Keychain. No reading is in it.
public struct MemberRecord: Codable, Sendable, Equatable, Identifiable {
    public enum Phase: String, Codable, Sendable {
        case active
        /// The business stopped paying: this goes on, within the person's own plan.
        case planEnded
        /// The one copy was sent, the end date passed, or the business closed it.
        case ended
        case left
    }

    struct Count: Codable, Sendable, Equatable {
        var records = 0
        var bytes = 0
    }

    /// Also what the server tells this iPhone's requests to join apart by.
    public var id: UUID
    public var host: String
    /// The invitation's, so that opening the same link again leads here.
    public var code: String
    public var invitation: MemberInvitation
    /// The name, email or code the business knows this person by.
    public var knownAs: String
    public var email: String?
    public var joinedAt: Date
    public internal(set) var connection: MemberConnection
    public internal(set) var phase = Phase.active
    /// Since when the person has it paused.
    public internal(set) var pausedAt: Date?
    /// Pauses whose days the person chose not to send.
    var skipped: [DateInterval] = []
    /// What the person did here and PulsHealth has not been told yet.
    public internal(set) var change: MemberClient.Change?
    /// The items left on, when PulsHealth has not been told that one is off.
    var untoldSelection: [String]?
    /// When the business's server last confirmed something, by item.
    public internal(set) var sent: [String: Date] = [:]
    /// Items that used to have readings and now come back empty. Health access
    /// is probably off; iOS does not say.
    public internal(set) var silent: [String] = []
    /// Since when `silent` has had anything in it.
    public internal(set) var silentSince: Date?
    /// Why the business's server turned the last upload down.
    public internal(set) var serverError: String?
    public internal(set) var lastCheckIn: Date?
    /// Everything there was to send at first has been sent.
    public internal(set) var hasCaughtUp = false
    /// Confirmed by the server since the last check-in that was answered.
    var counts: [String: Count] = [:]
    /// Up to where days have been counted, by item, and routes before
    /// `countedRoutes`. Optional, like that: a connection saved by an earlier
    /// build has neither.
    var countedThrough: [String: Date]?
    /// The workouts whose route was counted last, and where each began.
    var countedRoutes: [UUID: Date]?
    static let routesKept = 100
    /// A check-in whose answer never came. It goes again before the next one.
    var outbox: MemberCheckIn?
    var readableSince: Date?
    /// What the business sent, in an app that shows it. Optional, like all that
    /// follows: a connection saved by an earlier build has none of it.
    public internal(set) var inbox: MemberInbox?
    var inboxReadAt: Date?
    /// Up to which message the person has read.
    var readThrough: Date?
    var outgoing: [OutgoingAnswers]?
    var answeredRounds: [AnsweredRound]?
    /// What happened that a survey asks about, until it is answered or closes.
    var events: [SurveyEvent]?

    init(_ application: MemberApplication, joinedAt: Date = Date(), connection: MemberConnection) {
        id = application.id
        host = application.host
        code = application.code
        invitation = application.invitation
        knownAs = application.knownAs
        email = application.email
        self.joinedAt = joinedAt
        self.connection = connection
        self.connection.server.token = ""
    }

    public var business: String { invitation.business.name }

    /// Nothing will be sent any more, whatever anyone does.
    public var isOver: Bool { phase == .ended || phase == .left }

    public var isPausedByPerson: Bool { pausedAt != nil || connection.pausedBy == "person" }
    public var isWaiting: Bool { !isOver && connection.waiting == true }
    public var isPausedByBusiness: Bool { connection.pausedBy == "business" }

    /// The item's switch: nil for one that has none.
    ///
    /// What the invitation needs stays on while the business is there to need
    /// it. An item that was off when joining was not agreed to, so turning it
    /// on takes a new invitation.
    public func isOn(_ item: MemberInvitation.Item) -> Bool? {
        guard !isOver, connection.agreed.contains(item.key), item.optional || phase == .planEnded else { return nil }
        return connection.selection.contains(item.key)
    }

    /// Whether anything may leave this iPhone for the business now. What the
    /// person stopped here counts at once, before the server knows.
    func isSending(at now: Date = Date()) -> Bool {
        // A day longer than the end date, for what was recorded just before it.
        guard change == nil, pausedAt == nil, connection.endsAt.map({ now < $0.addingTimeInterval(86_400) }) ?? true
        else { return false }
        return phase == .planEnded || (phase == .active && connection.sending && !isWaiting)
    }

    /// Whether the business's plan covers it, past the person's own limits.
    public var isCovered: Bool { phase == .active && connection.covered }

    /// The last moment to read. One copy ends where it began.
    var readEnd: Date? { invitation.isOnce ? joinedAt : connection.endsAt }

    public var selection: SetupSelection { invitation.setup(for: connection.selection) }

    /// The same with more items, to ask for Health access before saying yes.
    public func setup(adding keys: [String]) -> SetupSelection {
        var invitation = invitation
        if keys.contains(HealthTypeCatalog.workoutIdentifier), let workouts = inbox?.request?.workouts {
            invitation.collection.workouts = workouts
        }
        return invitation.setup(for: connection.selection + keys.filter { !connection.selection.contains($0) })
    }

    /// Only what was agreed to goes out: no profile, no type that is not in the
    /// selection, no route without its switch, and none of the skipped pauses.
    func trimmed(_ batch: SyncBatch) -> SyncBatch {
        let selection = selection
        let series = Set(selection.series.map(\.seriesIdentity))
        func isSkipped(_ date: Date) -> Bool { skipped.contains { $0.start <= date && date < $0.end } }
        var batch = batch
        batch.profile = nil
        batch.activitySummaries = []
        batch.samples.removeAll { !selection.rawTypes.contains($0.type) || isSkipped($0.start) }
        batch.deletions.removeAll { !selection.rawTypes.contains($0.type) }
        // The whole series, not only its type: who agreed to an hourly maximum
        // did not agree to a daily average. And a total of a day that was partly
        // paused holds the paused part too.
        batch.aggregates.removeAll { row in
            !series.contains(row.seriesIdentity)
                || skipped.contains { $0.start < row.bucketEnd && row.bucketStart < $0.end }
        }
        batch.routes.removeAll { route in
            !selection.includesRoutes || (route.points.first.map { isSkipped($0.t) } ?? false)
        }
        batch.series.removeAll { series in
            !selection.includesEnhancedWorkouts || (series.points.first.map { isSkipped($0.t) } ?? false)
        }
        return batch
    }

    /// Notes what the server confirmed. `bytes` is the whole upload's.
    ///
    /// Each day, or other period, and each route counts once. The engine sends
    /// the last week's again every time, for what reached Health late: days
    /// oldest first, routes in either order.
    mutating func count(_ batch: SyncBatch, bytes: Int, at now: Date = Date()) {
        var confirmed: [String: Int] = [:]
        var new: [String: Int] = [:]
        var through = countedThrough ?? [:]
        for sample in batch.samples {
            confirmed[sample.type, default: 0] += 1
            new[sample.type, default: 0] += 1
        }
        let keys = Dictionary(
            connection.selection.compactMap { key in MemberInvitation.series(of: key).map { ($0.seriesIdentity, key) } },
            uniquingKeysWith: { first, _ in first })
        for row in batch.aggregates.sorted(by: { $0.bucketStart < $1.bucketStart }) where row.value != nil {
            guard let key = keys[row.seriesIdentity] else { continue }
            confirmed[key, default: 0] += 1
            guard row.bucketStart > through[key] ?? .distantPast else { continue }
            new[key, default: 0] += 1
            through[key] = row.bucketStart
        }
        for route in batch.routes {
            guard let start = route.points.first?.t else { continue }
            let key = MemberInvitation.routes
            confirmed[key, default: 0] += 1
            // A long route goes in several uploads, one part after the other.
            var routes = countedRoutes ?? [:]
            guard routes[route.workoutUUID] == nil, start > through[key] ?? .distantPast else { continue }
            new[key, default: 0] += 1
            routes[route.workoutUUID] = start
            if routes.count > Self.routesKept, let oldest = routes.min(by: { $0.value < $1.value }) {
                routes[oldest.key] = nil
                through[key] = max(through[key] ?? .distantPast, oldest.value)
            }
            countedRoutes = routes
        }
        countedThrough = through
        let total = confirmed.values.reduce(0, +)
        for (key, number) in new {
            counts[key, default: Count()].records += number
            counts[key, default: Count()].bytes += bytes * number / total
        }
        for key in confirmed.keys {
            sent[key] = now
            silent.removeAll { $0 == key }
        }
    }
}

extension SyncBatch {
    /// The same readings under IDs that belong to one member of one collection.
    ///
    /// A server stores an ID once, for whoever sent it first. Without this,
    /// someone who joins a collection that sends to a server they already use,
    /// such as the business owner trying it out, would have each reading in only
    /// one of the two places. It also keeps two businesses from finding out that
    /// they have the same person, by comparing HealthKit's IDs.
    func withIDs(for user: String) -> SyncBatch {
        func id(_ uuid: UUID) -> UUID { UUID(for: user, uuid) }
        var batch = self
        for i in batch.samples.indices { batch.samples[i].uuid = id(batch.samples[i].uuid) }
        for i in batch.deletions.indices { batch.deletions[i].uuid = id(batch.deletions[i].uuid) }
        for i in batch.routes.indices { batch.routes[i].workoutUUID = id(batch.routes[i].workoutUUID) }
        for i in batch.series.indices { batch.series[i].workoutUUID = id(batch.series[i].workoutUUID) }
        return batch
    }
}

extension UUID {
    /// The ID that one member of one collection has `id` under.
    init(for user: String, _ id: UUID) {
        self.init(for: user, withUnsafeBytes(of: id.uuid) { Data($0) })
    }

    init(for user: String, _ data: Data) {
        let hash = SHA256.hash(data: Data(user.lowercased().utf8) + data)
        var id = hash.withUnsafeBytes { $0.loadUnaligned(as: uuid_t.self) }
        // Version 8 and the usual variant: a well-formed UUID of one's own making.
        id.6 = id.6 & 0x0F | 0x80
        id.8 = id.8 & 0x3F | 0x80
        self.init(uuid: id)
    }
}

import Foundation

/// What an invitation says, as the PulsHealth server gives it.
public struct MemberInvitation: Codable, Sendable, Equatable {
    public struct Business: Codable, Sendable, Equatable {
        public var name: String
        public var verified: Bool
        public var logoUrl: String?
        public var privacyUrl: String?
        /// On the PulsHealth server itself.
        public var logo: URL? { logoUrl.flatMap(URL.init(string:)) }
        public var privacyNotice: URL? {
            privacyUrl.flatMap(URL.init(string:)).flatMap { $0.scheme?.lowercased() == "https" ? $0 : nil }
        }
    }

    public struct Item: Codable, Sendable, Equatable, Identifiable {
        /// A type identifier, `daily:` and one, `aggregate:` and a
        /// `RequestedAggregate`, or `routes`.
        public var key: String
        public var name: String
        public var detail: String
        public var optional: Bool
        public var id: String { key }
        public var isRoutes: Bool { key == MemberInvitation.routes }

        /// The type whose icon and Health access this item stands for.
        public var type: String { MemberInvitation.type(of: key) }
        /// False for a type that this iOS version, or this app, does not have.
        public var isAvailable: Bool {
            MemberInvitation.isAggregate(key)
                ? MemberInvitation.series(of: key) != nil : HealthTypeCatalog.descriptor(for: type) != nil
        }
    }

    public struct Collection: Codable, Sendable, Equatable {
        public var id: String
        public var title: String
        public var items: [Item]
        public var workouts: [String]
        /// `ongoing` or `once`.
        public var cadence: String
        /// Nil asks for everything there is.
        public var historyStart: Date?
        public var endsAt: Date?
        public var ethicsRef: String?
        /// The host their readings go to.
        public var server: String
        public var reminders = ReminderPolicy.standard
    }

    public var business: Business
    public var collection: Collection
    /// `name`, or `code` when the business knows people by a code it gave them.
    public var known: String
    /// What the business wants to know people by, besides a code: a name, an
    /// email address or both. Nil from a server that leaves it to the person.
    public var asksName: Bool?
    public var asksEmail: Bool?
    /// The code, when the link already holds it.
    public var code: String?
    /// Whether the business's plan has a place for this person.
    public var covered: Bool
    public var consentText: String?
    public var consentVersion: String

    static let daily = "daily:"
    static let aggregate = "aggregate:"
    static let routes = "routes"

    static func isAggregate(_ key: String) -> Bool { key.hasPrefix(daily) || key.hasPrefix(aggregate) }

    static func type(of key: String) -> String {
        if key == routes { return HealthTypeCatalog.workoutIdentifier }
        if key.hasPrefix(daily) { return String(key.dropFirst(daily.count)) }
        guard key.hasPrefix(aggregate) else { return key }
        return String(key.dropFirst(aggregate.count).prefix { $0 != ":" })
    }

    /// The one series an item stands for. Nil for readings as recorded, and for
    /// what this iPhone can't compute.
    static func series(of key: String) -> AggregateConfig? {
        if key.hasPrefix(daily) { return AggregateConfig.dailyDefault(for: type(of: key)) }
        guard key.hasPrefix(aggregate) else { return nil }
        return RequestedAggregate(text: String(key.dropFirst(aggregate.count)))?.config
    }

    public var isOnce: Bool { collection.cadence == "once" }
    public var asksForCode: Bool { known == "code" }
    public var asksForEmail: Bool { !asksForCode && asksEmail == true }
    public var asksForName: Bool { !asksForCode && (asksName ?? true || !asksForEmail) }

    /// The consent form, line by line and word for word. A study sends plain
    /// text, so a heading is what looks like one: a short line that starts a
    /// block, ends in no full stop and has its text right below it.
    public var consentLines: [(text: String, isHeading: Bool)] {
        let lines = (consentText ?? "").split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        func isBlank(_ index: Int) -> Bool {
            !lines.indices.contains(index) || lines[index].allSatisfy(\.isWhitespace)
        }
        return lines.indices.map { index in
            let line = lines[index]
            return (line, !isBlank(index) && isBlank(index - 1) && !isBlank(index + 1)
                && line.count <= 40 && !line.hasSuffix(".") && !line.hasSuffix(","))
        }
    }

    /// These items in the sync engine's terms. A type this iPhone does not have
    /// is left out, and so is the day it is asked for.
    func setup(for keys: [String]) -> SetupSelection {
        let types = keys.filter { $0 != Self.routes }
        let raw = types.filter { !Self.isAggregate($0) && HealthTypeCatalog.descriptor(for: $0) != nil }
        let daily = types.filter { $0.hasPrefix(Self.daily) }
            .map { String($0.dropFirst(Self.daily.count)) }
            .filter { AggregateConfig.dailyDefault(for: $0) != nil }
        let others = types.filter { $0.hasPrefix(Self.aggregate) }
            .compactMap { RequestedAggregate(text: String($0.dropFirst(Self.aggregate.count))) }
        let hasWorkouts = raw.contains(HealthTypeCatalog.workoutIdentifier)
        return SetupSelection(
            rawTypes: Set(raw), dailyTypes: Set(daily), aggregates: Set(others),
            includesEnhancedWorkouts: hasWorkouts && collection.workouts.contains("enhanced"),
            includesRoutes: hasWorkouts && keys.contains(Self.routes))
    }
}

/// Where the readings go and whether they should, as the PulsHealth server
/// gives it at every check-in.
public struct MemberConnection: Codable, Sendable, Equatable {
    public struct Server: Codable, Sendable, Equatable {
        public var url: URL
        public var user: String
        /// Empty in anything written to disk; the Keychain has it.
        public var token: String
    }

    public var status: String
    public var sending: Bool
    /// The business approves each person first, and has not yet. Nothing is
    /// sent, and unlike a pause nothing is left out later.
    public var waiting: Bool?
    /// `person` or `business`.
    public var pausedBy: String?
    public var covered: Bool
    public var selection: [String]
    /// The most that may be switched on: what was chosen when joining.
    public var agreed: [String]
    public var historyStart: Date?
    public var endsAt: Date?
    public var server: Server
    /// The business's own, and it may change it after people joined.
    public var reminders = ReminderPolicy.standard
    /// Changes whenever the inbox does. Nil while there is nothing in it.
    public var inboxAt: Date?
}

/// What the phone tells PulsHealth after it sent something: how much and when,
/// and never a reading. The server refuses a field it does not know.
struct MemberCheckIn: Codable, Sendable, Equatable {
    struct Entry: Codable, Sendable, Equatable {
        var type: String
        var records: Int?
        var bytes: Int?
        var lastSent: Date?
        var empty: Bool?
    }

    /// The same when it is sent again, so nothing counts twice.
    var id = UUID()
    var types: [Entry] = []
    var appVersion: String?
    var iosVersion: String?
    var backgroundRefresh: Bool?
    var readableSince: Date?
    var serverError: String?
    var finished = false
}

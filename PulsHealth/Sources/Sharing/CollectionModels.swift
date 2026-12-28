import Foundation
import PulsHealthSync

struct CollectionMetric: Codable, Hashable, Identifiable, Sendable {
    var type: String
    var function: String
    var required: Bool
    var unit: String?
    /// How long each value is for, and of which device. Nil for a day and for
    /// all devices, which are never written: requests, apps and stored values
    /// from before the others have neither.
    var interval: AggregateIntervalUnit?
    var devices: AggregateDeviceFilter?
    /// Tells apart two values asked of one type; the server builds the same.
    var id: String {
        [type, function, interval?.rawValue, devices?.rawValue].compactMap { $0 }.joined(separator: ":")
    }
    var name: String { HealthTypeCatalog.localizedName(for: type) }
    var detail: String {
        DataRequest.detail(
            type: type, function: AggregateFunction(rawValue: function), interval: interval ?? .day,
            devices: devices ?? .all)
    }
}
extension CollectionMetric {
    init(raw type: String) {
        self.init(type: type, function: "raw", required: true, unit: HealthTypeCatalog.descriptor(for: type)?.unitString)
    }
    init(_ aggregate: AggregateConfig) {
        self.init(
            type: aggregate.typeIdentifier, function: aggregate.function.rawValue, required: true,
            unit: aggregate.unitString, interval: aggregate.intervalUnit == .day ? nil : aggregate.intervalUnit,
            devices: aggregate.deviceFilter == .all ? nil : aggregate.deviceFilter)
    }
}
struct CollectionRequest: Codable, Identifiable, Sendable {
    var id: UUID
    var title: String
    var organizer: String
    var kind: String
    var purpose: String
    var contact: String
    var consentText: String
    var mode: String
    var historyDays: Int
    var durationDays: Int
    var retentionDays: Int
    var metrics: [CollectionMetric]
    var version: Int
    var status: String
    var listing: String
    var startAt: Int64? = nil
    var endAt: Int64? = nil
    var sharingStart: Date? { startAt.map { Date(timeIntervalSince1970: Double($0) / 1000) } }
    var sharingEnd: Date? { endAt.map { Date(timeIntervalSince1970: Double($0) / 1000) } }
    /// The end of a request that has none: the last millisecond the service
    /// accepts. The service needs an end, and an app that does not know this
    /// one shows the year 9999, so nobody agrees to less than they get.
    static let noEnd: Int64 = 253_402_300_799_999
    var hasNoEnd: Bool { endAt == Self.noEnd }
    /// How many days PulsHealth keeps what arrives when a request sets no time:
    /// a hundred years, so the service goes on counting days, and an app that
    /// does not know it shows them. The service takes no other over a year.
    static let openRetention = 36_500
    var hasOpenRetention: Bool { retentionDays == Self.openRetention }
    /// Nil for older requests, which count days from when someone joins.
    var period: SharingPeriod? {
        sharingStart.map { SharingPeriod(start: $0, end: hasNoEnd ? nil : sharingEnd) }
    }
    func allowsHistory(_ policy: SyncAccessPolicy, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        if let start = sharingStart { return policy.allowsExport(start: start, now: now, calendar: calendar) }
        return policy.historyDays.map { historyDays <= $0 } ?? true
    }
}
/// When a request collects, in words. Whole days read as days. One made on the
/// website may start and end at any minute, and then the minutes show: they are
/// what joining agrees to.
struct SharingPeriod {
    let start: Date
    /// Nil when it runs until someone stops it.
    let end: Date?

    func text(now: Date = Date(), calendar: Calendar = .gregorianCurrent) -> String {
        func isMidnight(_ date: Date) -> Bool { calendar.startOfDay(for: date) == date }
        func words(_ date: Date, showsTime: Bool) -> String {
            var style = Date.FormatStyle(date: .abbreviated, time: showsTime ? .shortened : .omitted)
            style.calendar = calendar; style.timeZone = calendar.timeZone
            return date.formatted(style)
        }
        let startsToday = isMidnight(start) && calendar.isDate(start, inSameDayAs: now)
        guard let end else {
            if startsToday { return String(localized: "From today, until you stop", comment: "When data is shared") }
            let day = words(start, showsTime: !isMidnight(start))
            return String(localized: "From \(day), until you stop", comment: "When data is shared. %@ is a date.")
        }
        let first = startsToday
            ? String(localized: "Today", comment: "The only day, or the first day of a range such as “Today to Mar 21, 2027”")
            : words(start, showsTime: !isMidnight(start))
        // The midnight that ends a day belongs to that day.
        let last = isMidnight(end) ? (calendar.date(byAdding: .day, value: -1, to: end) ?? end) : end
        if isMidnight(start), isMidnight(end), calendar.isDate(last, inSameDayAs: start) { return first }
        let final = words(last, showsTime: !isMidnight(end))
        return String(localized: "\(first) to \(final)", comment: "A range of dates")
    }
}
struct CollectionEnrollment: Codable, Identifiable, Sendable {
    var id: UUID
    var request: CollectionRequest
    var status: String
    var metrics: [CollectionMetric]
    var start: Date
    var end: Date
    var generation: Int
    var lastReceived: Date?
    var consentedAt: Date
    var deletionStatus: String? = nil
    var period: SharingPeriod { SharingPeriod(start: start, end: request.hasNoEnd ? nil : end) }
}
/// The service also lists the requests this account made. The app leaves them
/// out: making a link ends with the link, and the website manages them.
struct CollectionList: Decodable { var enrollments: [CollectionEnrollment] }
struct CollectionResponse<Value: Decodable>: Decodable { var result: Value; var token: String?; var invite: String? }
struct CollectionCommand: Encodable {
    var action: String
    var withdraw: Bool? = nil
    var id: UUID?
    var invite: String?
    var accepted: Bool?
    var version: Int?
    var metrics: [CollectionMetric]?
    var startAt: Int64?
    var endAt: Int64?
}
struct CollectionInvitation: Identifiable {
    var id: UUID
    var code: String?
    init(url: URL) throws {
        if url.scheme == "https" {
            guard url.host == PulsHealthDatabase.viewerURL.host, url.user == nil,
                  url.password == nil, url.port == nil, url.query == nil,
                  url.pathComponents.count == 3, url.pathComponents[1] == "collect",
                  url.path == "/collect/" + url.lastPathComponent,
                  let id = UUID(uuidString: url.lastPathComponent)
            else { throw CollectionError(String(localized: "This request link is not valid.")) }
            if let code = url.fragment, code.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression) == nil {
                throw CollectionError(String(localized: "This request link is not valid."))
            }
            self.id = id; self.code = url.fragment
            return
        }
        guard url.scheme == "puls", url.host == "collection", url.path.isEmpty,
              url.user == nil, url.password == nil, url.port == nil, url.fragment == nil,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              items.allSatisfy({ ["id", "invite"].contains($0.name) }),
              items.filter({ $0.name == "id" }).count == 1,
              items.filter({ $0.name == "invite" }).count <= 1,
              let value = items.first(where: { $0.name == "id" })?.value, let id = UUID(uuidString: value)
        else { throw CollectionError(String(localized: "This invitation is not valid.")) }
        let code = items.first(where: { $0.name == "invite" })?.value
        if let code, code.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression) == nil {
            throw CollectionError(String(localized: "This invitation is not valid."))
        }
        self.id = id; self.code = code
    }
    static func link(id: UUID, code: String) -> URL? {
        var url = URLComponents(url: PulsHealthDatabase.viewerURL.appending(path: "collect/" + id.uuidString.lowercased()), resolvingAgainstBaseURL: false)
        url?.fragment = code; return url?.url
    }
    init(id: UUID, code: String? = nil) { self.id = id; self.code = code }
}
/// Its message is for the screen, in the phone's language.
struct CollectionError: LocalizedError { var errorDescription: String?; init(_ message: String) { errorDescription = message } }

/// Both delivery methods enter the same review flow; parsing never starts sharing.
enum RequestInvitation {
    case file(DataRequest)
    case collection(CollectionInvitation)

    /// Whether a link is meant as a request, valid or not.
    static func isRequest(_ url: URL) -> Bool {
        (url.scheme == "puls" && ["collection", "request"].contains(url.host ?? ""))
            || (url.scheme == "https" && url.host == PulsHealthDatabase.viewerURL.host && url.path.hasPrefix("/collect/"))
    }

    init(_ text: String) throws {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text) else { throw CollectionError(String(localized: "Enter a valid request link.")) }
        if url.scheme == "puls", url.host == "request" {
            self = .file(try DataRequest.parse(text))
        } else {
            self = .collection(try CollectionInvitation(url: url))
        }
    }
}

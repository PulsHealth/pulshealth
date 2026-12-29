import Foundation

/// A link that asks for one copy of someone's data, for fixed dates, sent to
/// the server it names. Nothing is sent after that and nothing is connected.
///
/// ```
/// puls://once?url=…&token=…&user=…&types=…&daily=…&workouts=…
///     &from=2026-11-22&to=2026-12-21
/// ```
///
/// The items are a setup link's (`SetupSelection`) plus the two dates, but the
/// host is its own. An app from before one-time links ignores items it does
/// not know, so a `once` added to `puls://pair` would start an ongoing sync
/// there; a host it does not know, it refuses. For the same reason this link
/// never parses as a `PairingPayload`. `docs/setup-links.md` is the published
/// format.
public struct OneTimeLink: Sendable, Equatable {
    /// Where to send, and as whom. Its `selection` is never nil here.
    public let payload: PairingPayload
    public let selection: SetupSelection
    /// First and last calendar day asked for, `yyyy-MM-dd`, both included, in
    /// the time zone of the phone that opens the link. Either may be absent
    /// (`dates(now:calendar:)`).
    public let firstDay: String?
    public let lastDay: String?

    public static let host = "once"
    static let page = "/once"
    /// How far back a link without a first day reaches: what every plan allows.
    static let defaultDays = 30

    public enum Failure: LocalizedFailure, Equatable, Sendable {
        case notAOneTimeLink
        /// Part of the link is missing or unusable.
        case incomplete
        /// The link is fine except for the server's address.
        case invalidServerURL(ServerURLValidation.Failure)

        public var text: LocalizedStringResource {
            switch self {
            case .notAOneTimeLink:
                return LocalizedStringResource("That is not a one-time link.", bundle: .package)
            case .incomplete:
                return LocalizedStringResource(
                    "This link isn’t complete, so nothing was sent. Open the whole link from the message, or ask whoever sent it for a new one.",
                    bundle: .package)
            case .invalidServerURL(let failure):
                return LocalizedStringResource(
                    "The server address in this link can’t be used, so nothing was sent. \(String(localized: failure.text))",
                    bundle: .package, comment: "Then a whole sentence that says what is wrong with the address.")
            }
        }
    }

    /// Whether `text` is meant to be one, usable or not.
    public static func recognizes(_ text: String) -> Bool {
        switch PairingPayload.items(in: text, host: host, page: page) {
        case .failure(.notAPairingCode): return false
        default: return true
        }
    }

    public static func parse(_ text: String) -> Result<OneTimeLink, Failure> {
        switch PairingPayload.items(in: text, host: host, page: page) {
        case .failure(.notAPairingCode): return .failure(.notAOneTimeLink)
        case .failure(.invalidServerURL(let failure)): return .failure(.invalidServerURL(failure))
        case .failure: return .failure(.incomplete)
        case .success(let link):
            // A date the app cannot read must not quietly become another one.
            func day(_ name: String) -> Result<String?, Failure> {
                guard let text = link.values[name] else { return .success(nil) }
                return isDay(text) ? .success(text) : .failure(.incomplete)
            }
            guard let selection = link.payload.selection,
                  case .success(let first) = day("from"), case .success(let last) = day("to")
            else { return .failure(.incomplete) }
            if let first, let last, first > last { return .failure(.incomplete) }
            return .success(OneTimeLink(
                payload: link.payload, selection: selection, firstDay: first, lastDay: last))
        }
    }

    // MARK: - Dates

    /// The whole days the link asks for, as `[start, end)` on this phone.
    ///
    /// They end with yesterday at the latest: today is not over, and a daily
    /// total of half a day would be a wrong number that nothing corrects
    /// later. Without a last day they end with yesterday; without a first day
    /// they are the 30 days before the end. Nil when no asked-for day is over.
    public func dates(now: Date, calendar: Calendar = .gregorianCurrent) -> Range<Date>? {
        let today = calendar.startOfDay(for: now)
        var end = today
        if let lastDay, let last = Self.date(lastDay, in: calendar),
           let after = calendar.date(byAdding: .day, value: 1, to: last) {
            end = min(calendar.startOfDay(for: after), today)
        }
        let start = firstDay.flatMap { Self.date($0, in: calendar) }
            ?? calendar.date(byAdding: .day, value: -Self.defaultDays, to: end) ?? end
        return start < end ? start..<end : nil
    }

    private static func isDay(_ text: String) -> Bool {
        text.range(of: "^(19|20)[0-9]{2}-[0-9]{2}-[0-9]{2}$", options: .regularExpression) != nil
            && date(text, in: .gregorianCurrent) != nil
    }

    /// Local midnight of a `yyyy-MM-dd`, or nil for a day that does not exist.
    private static func date(_ text: String, in calendar: Calendar) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        // Noon exists every day; midnight does not where the clocks change then.
        let wanted = DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)
        guard let noon = calendar.date(from: wanted) else { return nil }
        let found = calendar.dateComponents([.year, .month, .day], from: noon)
        guard found.year == parts[0], found.month == parts[1], found.day == parts[2] else { return nil }
        return calendar.startOfDay(for: noon)
    }
}

extension Calendar {
    /// Link dates are Gregorian whatever calendar the phone is set to.
    public static var gregorianCurrent: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }
}

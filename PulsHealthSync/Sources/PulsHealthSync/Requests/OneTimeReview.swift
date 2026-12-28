import Foundation

/// What a person sees, and may change, before a one-time link sends anything.
///
/// The server, the types and their switches are a setup link's
/// (`SetupLinkReview`), judged as if the app had no database: a copy goes
/// beside whatever sync there is and never replaces it. What this adds is the
/// dates, and the plan. Export's limits apply, not sync's: any number of
/// types, and on Free the last 30 days.
public struct OneTimeReview: Sendable, Equatable, Identifiable {
    public let link: OneTimeLink
    /// The server and the switches.
    public var request: SetupLinkReview
    /// When this phone last sent a copy to the same server and user.
    public let lastSent: Date?
    /// The dates are worked out once, for the moment the link was opened, so
    /// that what is sent is what was on screen.
    private let openedAt: Date
    private let calendar: Calendar

    public var id: UUID { request.id }

    public init?(
        link: OneTimeLink, lastSent: Date? = nil,
        now: Date = Date(), calendar: Calendar = .gregorianCurrent
    ) {
        guard let request = SetupLinkReview(payload: link.payload, connections: [])
        else { return nil }
        self.link = link
        self.request = request
        self.lastSent = lastSent
        openedAt = now
        self.calendar = calendar
    }

    // MARK: - Dates

    /// The days the link asks for that are over, whatever the plan.
    public var requestedDates: Range<Date>? { link.dates(now: openedAt, calendar: calendar) }

    /// The days that would be sent. Nil when the plan, or the calendar, leaves none.
    public func dates(_ policy: SyncAccessPolicy) -> Range<Date>? {
        guard let requested = requestedDates else { return nil }
        let earliest = policy.earliestDate(now: openedAt, calendar: calendar) ?? requested.lowerBound
        let start = max(requested.lowerBound, earliest)
        return start < requested.upperBound ? start..<requested.upperBound : nil
    }

    /// Whether the plan holds back some of the days the link asks for.
    public func isShortened(_ policy: SyncAccessPolicy) -> Bool {
        requestedDates != nil && dates(policy) != requestedDates
    }

    /// The last day of a range, for showing it: the range's end is the
    /// midnight after it.
    public func lastDay(of dates: Range<Date>) -> Date {
        calendar.date(byAdding: .day, value: -1, to: dates.upperBound) ?? dates.lowerBound
    }

    public func canContinue(_ policy: SyncAccessPolicy) -> Bool {
        !request.selection.typeIdentifiers.isEmpty && dates(policy) != nil
    }

    // MARK: - What it says

    /// As on a setup link, a name is only what the link's author typed.
    public var title: String {
        link.payload.name.map {
            String(localized: "Send a copy of your data to \($0)?", bundle: .module, comment: "Title. The placeholder is the name of a person or a business.")
        } ?? String(localized: "Send a copy of your data to this server?", bundle: .module, comment: "Title")
    }
    public static let agreement = SetupLinkReview.agreement

    public var notices: [String] {
        var notices = request.notices
        if let lastSent {
            notices.append(
                String(
                    localized: "You sent this server a copy on \(lastSent.formatted(date: .abbreviated, time: .omitted)). Continuing sends another.",
                    bundle: .module, comment: "The placeholder is a date."))
        }
        return notices
    }

    /// For the review's privacy details, not the review itself.
    public var privacyNotes: [String] {
        request.sharingNotes + [
            String(
                localized: "Your own sync and exports don’t change.", bundle: .module),
            String(
                localized: "What you send stays on that server. Ask whoever sent you the link if you want it deleted.", bundle: .module),
            String(
                localized: "PulsHealth keeps a note of the server, dates and types in Connection history, on this iPhone only.", bundle: .module,
                comment: "Connection history is a screen of the app."),
        ]
    }

    /// Why the dates keep it from continuing. A copy the plan merely shortens
    /// needs no sentence: the dates and the plan are on screen.
    public func datesProblem(_ policy: SyncAccessPolicy) -> String? {
        guard requestedDates != nil else { return String(localized: "These days aren’t over yet.", bundle: .module, comment: "The dates that are to be sent") }
        return dates(policy) == nil ? String(localized: "The Free plan can’t send dates this old.", bundle: .module) : nil
    }
}

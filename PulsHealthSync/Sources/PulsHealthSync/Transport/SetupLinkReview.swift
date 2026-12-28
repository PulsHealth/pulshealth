import Foundation

/// What a person sees, and may change, before a setup link does anything:
/// which server asks and what it asks for. Continuing adds one more server; the
/// ones the app syncs to already are left alone.
///
/// A setup link is an ordinary pairing link that also says which data to send
/// (`SetupSelection`). Any web page or message can carry one, so like
/// `PairingConfirmation` this is shown before the link touches a setting or
/// the app contacts the server it names. Unlike that prompt it is the whole
/// setup: Continue tests the connection, asks iOS for Health access and
/// starts the sync, so everything those steps lead to is said here.
///
/// Pure on purpose: what the screen says and what Continue writes are decided
/// here, away from SwiftUI, so they can be tested.
public struct SetupLinkReview: Sendable, Equatable, Identifiable {
    /// One type the link asks for, with how much of it is sent.
    public struct Item: Sendable, Equatable, Identifiable {
        /// The type's identifier (a key into `HealthTypeCatalog`).
        public let id: String
        public let name: String
        public let detail: String
    }

    public let id: UUID
    public let payload: PairingPayload
    /// What the link asked for. `selection` is what is left of it.
    public let requested: SetupSelection
    /// `host[:port][/path]` of the server that asks. The one fact the person
    /// has to check, so it is always on screen.
    public let serverLabel: String
    /// Plain `http://`, which parsing allows only for a local-network host.
    public let isUnencrypted: Bool
    /// The link names a server already in use, for the same user: Continue
    /// updates that connection, whose progress and start date stay.
    public let keepsConnection: Bool
    /// The server is already in use, as another user. That is two connections.
    public let isSecondUser: Bool
    /// Where the sync would start from.
    public let startDate: Date

    /// The types the person switched off.
    public private(set) var declined: Set<String> = []
    /// The types to start with on a plan that does not allow all of them; empty
    /// when it does. The person can swap them for others.
    private(set) var suggested: Set<String> = []
    /// What `fit(to:)` switched off, as opposed to the person.
    private var leftOut: Set<String> = []
    /// What this connection sends already, when the link is for one in use.
    private let sentAlready: Set<String>
    /// Whether to send GPS routes with workouts: on when the link asks for
    /// them, and the person's to switch off without giving up the workouts.
    public var includesRoutes: Bool

    /// Nil for a payload with no selection, which is an ordinary pairing code.
    ///
    /// - Parameter connections: the *applied* configurations, where data goes
    ///   today, not half-edited drafts.
    public init?(payload: PairingPayload, connections: [SyncConfiguration], id: UUID = UUID()) {
        guard let requested = payload.selection else { return nil }
        self.id = id
        self.payload = payload
        self.requested = requested
        let target = ServerIdentity(url: payload.serverURL, userID: payload.userID)
        let confirmation = PairingConfirmation(payload: payload, connected: [], destination: .settings)
        serverLabel = confirmation.serverLabel
        isUnencrypted = confirmation.isUnencrypted
        let existing = connections.first { target != nil && ServerIdentity(configuration: $0) == target }
        keepsConnection = existing != nil
        isSecondUser = existing == nil
            && connections.contains { ServerIdentity(configuration: $0)?.serverLabel == target?.serverLabel }
        sentAlready = existing?.observedTypeIdentifiers ?? []
        startDate = (existing ?? SyncConfiguration()).startDate
        includesRoutes = requested.includesRoutes
    }

    /// The same review with the same choices, compared with what was applied
    /// while it was waiting.
    public func updated(connections: [SyncConfiguration]) -> SetupLinkReview {
        guard var review = SetupLinkReview(payload: payload, connections: connections, id: id) else { return self }
        review.declined = declined
        review.suggested = suggested
        review.leftOut = leftOut
        review.includesRoutes = includesRoutes
        return review
    }

    // MARK: - What it asks for

    /// The types the link asks for that this iPhone can send: the ones chosen
    /// for the plan (`fit(to:)`), then workouts, then the rest by name.
    public var items: [Item] {
        requested.typeIdentifiers
            .compactMap(HealthTypeCatalog.descriptor(for:))
            .sorted {
                let chosen = (suggested.contains($0.identifier), suggested.contains($1.identifier))
                if chosen.0 != chosen.1 { return chosen.0 }
                let workouts = ($0.kind == .workout, $1.kind == .workout)
                if workouts.0 != workouts.1 { return workouts.0 }
                return $0.localizedName.localizedStandardCompare($1.localizedName) == .orderedAscending
            }
            .map { Item(id: $0.identifier, name: $0.localizedName, detail: requested.detail(for: $0.identifier)) }
    }

    public func includes(_ identifier: String) -> Bool {
        requested.typeIdentifiers.contains(identifier) && !declined.contains(identifier)
    }

    public mutating func set(_ identifier: String, included: Bool) {
        guard requested.typeIdentifiers.contains(identifier) else { return }
        if included { declined.remove(identifier) } else { declined.insert(identifier) }
        leftOut.remove(identifier)
    }

    /// The types most people want, in the order they are kept when a plan does
    /// not allow all that a link asks for.
    private static let preferred = [
        HealthTypeCatalog.workoutIdentifier, "HKQuantityTypeIdentifierStepCount", "HKQuantityTypeIdentifierHeartRate",
        "HKCategoryTypeIdentifierSleepAnalysis", "HKQuantityTypeIdentifierBodyMass",
        "HKQuantityTypeIdentifierActiveEnergyBurned", "HKQuantityTypeIdentifierRestingHeartRate",
    ]

    /// Switches off what the plan does not allow, so that the review opens with
    /// a choice that can continue. Called again when the plan changes, it
    /// starts from what the person left on and brings back only what it
    /// switched off itself.
    public mutating func fit(to policy: SyncAccessPolicy) {
        declined.subtract(leftOut)
        (leftOut, suggested) = ([], [])
        let wanted = selection.typeIdentifiers
        guard let limit = policy.maximumTypes, policy.typesOverLimit(wanted) > 0 else { return }
        // A type another server gets already is not one more.
        let free = wanted.intersection(policy.typesElsewhere)
        let room = max(0, limit - policy.typesElsewhere.count)
        func rank(_ id: String) -> Int {
            sentAlready.contains(id) ? -1 : Self.preferred.firstIndex(of: id) ?? Self.preferred.count
        }
        let others = items.map(\.id).filter { wanted.contains($0) && !free.contains($0) }
            .enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
        let kept = free.union(others.prefix(room).map(\.element))
        // Nothing to start with, or the other servers are over the limit
        // alone: `limitNotice` says so, and choosing for the person won't help.
        guard !kept.isEmpty, policy.typesOverLimit(kept) == 0 else { return }
        suggested = kept
        leftOut = wanted.subtracting(kept)
        declined.formUnion(leftOut)
    }

    /// "Free sends 5 of these 14", while `fit(to:)` had to choose.
    public var planNotice: String? {
        suggested.isEmpty ? nil : String(
            localized: "Free sends \(suggested.count) of these \(requested.typeIdentifiers.count)", bundle: .module,
            comment: "Free is the plan without a subscription. Two numbers of data types, such as 5 of these 14.")
    }

    /// Whether the routes switch belongs on screen: the link asks for routes,
    /// and there are workouts for them to go with.
    public var offersRoutes: Bool {
        requested.includesRoutes && includes(HealthTypeCatalog.workoutIdentifier)
    }

    /// What Continue would send: the link's request without what was declined.
    public var selection: SetupSelection {
        let left = requested.without(declined)
        return SetupSelection(
            rawTypes: left.rawTypes, dailyTypes: left.dailyTypes, aggregates: left.aggregates,
            includesEnhancedWorkouts: left.includesEnhancedWorkouts,
            includesRoutes: left.includesRoutes && includesRoutes)
    }

    // MARK: - Whether it can continue

    /// How many types are too many for the plan, with what the person's other
    /// servers send counted in.
    public func typesOverLimit(_ policy: SyncAccessPolicy) -> Int {
        policy.typesOverLimit(selection.typeIdentifiers)
    }

    public func canContinue(_ policy: SyncAccessPolicy) -> Bool {
        !selection.typeIdentifiers.isEmpty && typesOverLimit(policy) == 0
    }

    /// Why the plan does not let it continue, and how to change that. A type
    /// that another server gets already is not one more, so switching it off
    /// here would not help. Nil within the plan.
    public func limitNotice(_ policy: SyncAccessPolicy) -> String? {
        let excess = typesOverLimit(policy)
        guard excess > 0, let limit = policy.maximumTypes else { return nil }
        guard !policy.typesElsewhere.isEmpty else {
            return String(
                localized: "The Free plan sends up to \(limit) types. Switch off \(excess) to continue.", bundle: .module,
                comment: "Both numbers count types of health data.")
        }
        let new = selection.typeIdentifiers.subtracting(policy.typesElsewhere)
        // Switching off everything is no way to continue.
        guard excess <= new.count, excess < selection.typeIdentifiers.count else {
            return String(
                localized: "The Free plan sends up to \(limit) types across all your servers, and your other servers already send \(policy.typesElsewhere.count).",
                bundle: .module, comment: "Both numbers count types of health data.")
        }
        return new.count == selection.typeIdentifiers.count
            ? String(
                localized: "The Free plan sends up to \(limit) types across all your servers. Switch off \(excess) to continue.",
                bundle: .module, comment: "Both numbers count types of health data.")
            : String(
                localized: "The Free plan sends up to \(limit) types across all your servers. Switch off \(excess) that your other servers don’t send.",
                bundle: .module, comment: "Both numbers count types of health data.")
    }

    // MARK: - What it says

    /// The server's address is always above it, with `unverified`: a name is
    /// only what the link's author typed.
    public var title: String {
        payload.name.map { String(localized: "Send your data to \($0)?", bundle: .module, comment: "Title. The placeholder is the name of a person or a business.") }
            ?? String(localized: "Send your data to this server?", bundle: .module, comment: "Title")
    }
    /// Above Continue, always on screen with it: what tapping it agrees to.
    /// `docs/setup-links.md` quotes it. One sentence: the rest is behind
    /// Privacy details, right below it.
    public static let agreement = String(
        localized: "By tapping Continue, you agree to share this with whoever runs this server, who is responsible for your data.",
        bundle: .module, comment: "Continue is the button below.")
    /// The same sentence on every review, whoever asks: a person ("who") or,
    /// with "which", a business. `recipient` is a name.
    public static func agreement(with recipient: String, _ pronoun: String = "who") -> String {
        pronoun == "which"
            ? String(
                localized: "By tapping Continue, you agree to share this with \(recipient), which is responsible for your data.",
                bundle: .module, comment: "Continue is the button below. The placeholder is the name of a business.")
            : String(
                localized: "By tapping Continue, you agree to share this with \(recipient), who is responsible for your data.",
                bundle: .module, comment: "Continue is the button below. The placeholder is the name of a person.")
    }
    /// For a request whose author gave no name.
    public static let agreementWithUnnamedAuthor = String(
        localized: "By tapping Continue, you agree to share this with whoever made this request, who is responsible for your data.",
        bundle: .module, comment: "Continue is the button below.")
    /// Under the server's name, on every link: anyone can make one, and the
    /// page on pulshealth.com that opens them does not make them ours. The
    /// privacy details say what to do about it.
    public static var unverified: String { String(localized: "Not verified", bundle: .module, comment: "Below a server’s name: PulsHealth has not checked who runs it") }

    /// The one notice that is a warning.
    public static let unencrypted = String(
        localized: "This server uses plain http://, so the connection is not encrypted. Use it only on a network you trust.",
        bundle: .module)

    /// What continuing would change, or what is unusual about the link. Empty
    /// for a new, encrypted server, the ordinary case.
    public var notices: [String] {
        var notices: [String] = []
        if keepsConnection {
            notices.append(
                String(
                    localized: "You already send to this server. Continuing replaces its saved token, and the data you send becomes what is chosen below.",
                    bundle: .module))
        } else if isSecondUser {
            notices.append(PairingConfirmation.sameServerOtherUser)
        }
        if isUnencrypted { notices.append(Self.unencrypted) }
        if requested.unavailableCount > 0 {
            notices.append(
                String(
                    localized: "\(requested.unavailableCount) items in this link can’t be sent from this iPhone and are left out.",
                    bundle: .module))
        }
        return notices
    }

    /// What goes along with the data that the list of types does not show, and
    /// what does not. Read by whoever opens the review's privacy details, so
    /// the review itself stays short.
    public var privacyNotes: [String] {
        sharingNotes + [
            String(localized: "To stop, remove this server in Connections. What it already has stays there.", bundle: .module, comment: "Connections is a tab of the app."),
        ]
    }

    /// The notes that are also true of one copy (`OneTimeReview`).
    var sharingNotes: [String] {
        var notes = [
            String(
                localized: "Your data goes straight from this iPhone to this server. PulsHealth hasn’t checked who runs it, and can’t get back what was sent. Continue only if you know who sent you the link.",
                bundle: .module),
        ]
        if !selection.rawTypes.isEmpty {
            notes.append(
                String(
                    localized: "Each reading includes the name of the app or device that recorded it, such as the name you gave your Apple Watch.",
                    bundle: .module))
        }
        // A database already in use may have been given the profile before.
        if !keepsConnection {
            notes.append(String(localized: "Your name, email and other PulsHealth profile details are not sent.", bundle: .module))
        }
        return notes
    }

    /// Why the server turned the link down, for the person holding the phone.
    /// They are rarely the one who runs it, so each says what to do next.
    public static func problem(for result: ConnectionTestResult) -> String? {
        switch result {
        case .ok, .okNoCapabilities:
            return nil
        case .tokenRejected, .userMismatch:
            return String(
                localized: "The server didn’t accept this link. It may have expired or been replaced. Ask whoever sent it for a new one.",
                bundle: .module)
        case .unsupportedProtocol:
            return String(
                localized: "This server doesn’t support this version of PulsHealth. Tell whoever sent you the link.",
                bundle: .module)
        case .unreachable, .serverError:
            return String(
                localized: "The server can’t be reached right now. Check your connection and try again, or tell whoever sent you the link.",
                bundle: .module)
        }
    }

    // MARK: - Continue

    /// Writes the server and what is left of the link's request into
    /// `configuration`: the connection's applied one when the link names a
    /// server already in use, and otherwise an empty one.
    ///
    /// The profile on Settings → Profile (name, email, date of birth, sex) belongs
    /// to the database it was entered for. A link to another one must not carry
    /// it there, whatever `configuration` held: nothing on the review asked, and
    /// the server on the other end may be someone else's.
    public func commit(to configuration: inout SyncConfiguration) {
        payload.apply(to: &configuration)
        selection.apply(to: &configuration, keepingSeries: keepsConnection)
        configuration.startDate = startDate
        guard !keepsConnection else { return }
        configuration.isSetUpByLink = true
        configuration.userName = nil
        configuration.userEmail = nil
        configuration.userDateOfBirth = nil
        configuration.userBiologicalSex = nil
    }
}

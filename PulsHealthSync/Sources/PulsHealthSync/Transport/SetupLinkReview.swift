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
                return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
            }
            .map { Item(id: $0.identifier, name: $0.displayName, detail: requested.detail(for: $0.identifier)) }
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
        suggested.isEmpty ? nil : "Free sends \(suggested.count) of these \(requested.typeIdentifiers.count)"
    }

    /// Whether the routes switch belongs on screen: the link asks for routes,
    /// and there are workouts for them to go with.
    public var offersRoutes: Bool {
        requested.includesRoutes && includes(HealthTypeCatalog.workoutIdentifier)
    }

    /// What Continue would send: the link's request without what was declined.
    public var selection: SetupSelection {
        let raw = requested.rawTypes.subtracting(declined)
        let sendsWorkouts = raw.contains(HealthTypeCatalog.workoutIdentifier)
        return SetupSelection(
            rawTypes: raw,
            dailyTypes: requested.dailyTypes.subtracting(declined),
            includesEnhancedWorkouts: sendsWorkouts && requested.includesEnhancedWorkouts,
            includesRoutes: sendsWorkouts && requested.includesRoutes && includesRoutes)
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
            return "The Free plan sends up to \(limit) types. Switch off \(excess) to continue."
        }
        let plan = "The Free plan sends up to \(limit) types across all your servers"
        let new = selection.typeIdentifiers.subtracting(policy.typesElsewhere)
        // Switching off everything is no way to continue.
        guard excess <= new.count, excess < selection.typeIdentifiers.count else {
            return "\(plan), and your other servers already send \(policy.typesElsewhere.count)."
        }
        return new.count == selection.typeIdentifiers.count
            ? "\(plan). Switch off \(excess) to continue."
            : "\(plan). Switch off \(excess) that your other servers don’t send."
    }

    // MARK: - What it says

    /// The server's address is always above it, with `unverified`: a name is
    /// only what the link's author typed.
    public var title: String { payload.name.map { "Send your data to \($0)?" } ?? "Send your data to this server?" }
    /// Above Continue, always on screen with it: what tapping it agrees to.
    /// `docs/setup-links.md` quotes it.
    public static let agreement = agreementToSend + " You can stop at any time."
    /// The part that is also true of one copy (`OneTimeReview`).
    static let agreementToSend =
        "By tapping Continue, you agree to send this data to whoever runs this server. "
        + "They are responsible for it, and PulsHealth can’t get it back. "
        + "Continue only if you know who sent you the link."
    /// Under the server's name, on every link: anyone can make one, and the
    /// page on pulshealth.com that opens them does not make them ours. Two
    /// words are enough, because `agreement` says what to do about it.
    public static let unverified = "Not verified"

    /// The one notice that is a warning.
    public static let unencrypted =
        "This server uses plain http://, so the connection is not encrypted. Use it only on a network you trust."

    /// What continuing would change, or what is unusual about the link. Empty
    /// for a new, encrypted server, the ordinary case.
    public var notices: [String] {
        var notices: [String] = []
        if keepsConnection {
            notices.append(
                "You already send to this server. Continuing replaces its saved token, "
                    + "and the data you send becomes what is chosen below.")
        } else if isSecondUser {
            notices.append(
                "You already send to this server as a different user. \(PairingConfirmation.storedOnce)")
        }
        if isUnencrypted { notices.append(Self.unencrypted) }
        if requested.unavailableCount > 0 {
            notices.append(
                requested.unavailableCount == 1
                    ? "One item in this link can’t be sent from this iPhone and is left out."
                    : "\(requested.unavailableCount) items in this link can’t be sent from this iPhone and are left out.")
        }
        return notices
    }

    /// What goes along with the data that the list of types does not show, and
    /// what does not. Read by whoever opens the review's privacy details, so
    /// the review itself stays short.
    public var privacyNotes: [String] {
        sharingNotes + ["To stop, remove this server in Connections. What it already has stays there."]
    }

    /// The notes that are also true of one copy (`OneTimeReview`).
    var sharingNotes: [String] {
        var notes = ["Your data goes straight from this iPhone to this server. PulsHealth hasn’t checked who runs it."]
        if !selection.rawTypes.isEmpty {
            notes.append(
                "Each reading includes the name of the app or device that recorded it, "
                    + "such as the name you gave your Apple Watch.")
        }
        // A database already in use may have been given the profile before.
        if !keepsConnection {
            notes.append("Your name, email and other PulsHealth profile details are not sent.")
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
            return "The server didn’t accept this link. It may have expired or been replaced. Ask whoever sent it for a new one."
        case .unsupportedProtocol:
            return "This server doesn’t support this version of PulsHealth. Tell whoever sent you the link."
        case .unreachable, .serverError:
            return "The server can’t be reached right now. Check your connection and try again, or tell whoever sent you the link."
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

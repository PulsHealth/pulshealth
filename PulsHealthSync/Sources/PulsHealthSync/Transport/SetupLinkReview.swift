import Foundation

/// What a person sees, and may change, before a setup link does anything:
/// which server asks, what it asks for, and what continuing would replace.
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
    /// How the link's server relates to the one the app syncs to now.
    public let effect: PairingConfirmation.Effect
    /// The link names the database already in use, for the same user: its
    /// progress and start date stay.
    public let keepsConnection: Bool
    /// Where the sync would start from.
    public let startDate: Date

    /// The types the person switched off.
    public private(set) var declined: Set<String> = []
    /// Whether to send GPS routes with workouts: on when the link asks for
    /// them, and the person's to switch off without giving up the workouts.
    public var includesRoutes: Bool

    /// Nil for a payload with no selection, which is an ordinary pairing code.
    ///
    /// - Parameter applied: the *applied* configuration, where data goes
    ///   today, not a half-edited draft.
    public init?(payload: PairingPayload, applied: SyncConfiguration, id: UUID = UUID()) {
        guard let requested = payload.selection else { return nil }
        self.id = id
        self.payload = payload
        self.requested = requested
        let confirmation = PairingConfirmation(
            payload: payload, currentServerURL: applied.serverURL,
            currentUserID: applied.userID, destination: .settings)
        serverLabel = confirmation.serverLabel
        isUnencrypted = confirmation.isUnencrypted
        effect = confirmation.effect
        keepsConnection = confirmation.effect == .sameServer && !confirmation.userChanges
        startDate = keepsConnection ? applied.startDate : SyncConfiguration().startDate
        includesRoutes = requested.includesRoutes
    }

    /// The same review with the same choices, compared with a configuration
    /// that was applied while it was waiting.
    public func updated(applied: SyncConfiguration) -> SetupLinkReview {
        guard var review = SetupLinkReview(payload: payload, applied: applied, id: id) else { return self }
        review.declined = declined
        review.includesRoutes = includesRoutes
        return review
    }

    // MARK: - What it asks for

    /// The types the link asks for that this iPhone can send, workouts first
    /// and the rest by name.
    public var items: [Item] {
        requested.typeIdentifiers
            .compactMap(HealthTypeCatalog.descriptor(for:))
            .sorted {
                let workouts = ($0.kind == .workout, $1.kind == .workout)
                if workouts.0 != workouts.1 { return workouts.0 }
                return $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
            }
            .map { Item(id: $0.identifier, name: $0.displayName, detail: detail(for: $0.identifier)) }
    }

    private func detail(for identifier: String) -> String {
        let daily = requested.dailyTypes.contains(identifier)
            ? AggregateConfig.dailyDefault(for: identifier).map {
                "one \($0.function.plainName.lowercased()) a day"
            } : nil
        let raw: String? = !requested.rawTypes.contains(identifier) ? nil
            : identifier != HealthTypeCatalog.workoutIdentifier ? "every reading"
            : requested.includesEnhancedWorkouts
                ? "each workout, with heart rate, pace and splits"
                : "each workout’s type, time, distance and energy"
        let text = [raw, daily].compactMap { $0 }.joined(separator: ", and ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    public func includes(_ identifier: String) -> Bool {
        requested.typeIdentifiers.contains(identifier) && !declined.contains(identifier)
    }

    public mutating func set(_ identifier: String, included: Bool) {
        guard requested.typeIdentifiers.contains(identifier) else { return }
        if included { declined.remove(identifier) } else { declined.insert(identifier) }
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

    /// How many types have to go before the plan allows the rest.
    public func typesOverLimit(_ policy: SyncAccessPolicy) -> Int {
        policy.maximumTypes.map { max(0, selection.typeIdentifiers.count - $0) } ?? 0
    }

    public func canContinue(_ policy: SyncAccessPolicy) -> Bool {
        !selection.typeIdentifiers.isEmpty && typesOverLimit(policy) == 0
    }

    // MARK: - What it says

    public static let title = "Send your data to this server?"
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
    /// for a first, encrypted database, the ordinary case.
    public var notices: [String] {
        var notices: [String] = []
        switch effect {
        case .firstServer:
            break
        case .sameServer where keepsConnection:
            notices.append(
                "You already send to this server. Continuing replaces its saved token, "
                    + "and the data you send becomes what is chosen below.")
        case .sameServer:
            notices.append(
                "You already send to this server as a different user. Continuing adds this user and "
                    + "switches to it. The other one stays saved under Connections.")
        case .replacesServer(let current):
            notices.append(
                "PulsHealth sends to \(current) now. Continuing switches to this server instead. "
                    + "\(current) stays saved under Connections, so you can switch back.")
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

    /// Writes the server and what is left of the link's request into a copy of
    /// the *applied* configuration.
    ///
    /// The profile on Settings → Profile (name, email, date of birth, sex) belongs
    /// to the database it was entered for. A link to another one must not carry
    /// it there: nothing on the review asked, and the server on the other end
    /// may be someone else's. The previous database keeps its own copy.
    public func commit(to configuration: inout SyncConfiguration) {
        payload.apply(to: &configuration)
        selection.apply(to: &configuration, keepingSeries: keepsConnection)
        configuration.startDate = startDate
        guard !keepsConnection else { return }
        configuration.userName = nil
        configuration.userEmail = nil
        configuration.userDateOfBirth = nil
        configuration.userBiologicalSex = nil
    }
}

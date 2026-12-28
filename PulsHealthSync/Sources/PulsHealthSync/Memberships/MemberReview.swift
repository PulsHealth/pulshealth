import Foundation

/// A request to join, as it was sent. Kept until it is answered: the server
/// takes the same `id` for the same person, and a personal link that got
/// through once can't be read again.
public struct MemberApplication: Codable, Sendable, Equatable {
    public var id = UUID()
    public var host: String
    public var code: String
    public var invitation: MemberInvitation
    /// A name, an email address or the code the business gave this person.
    public var knownAs: String
    /// Only for an invitation that asks for it. The same as `knownAs` for one
    /// that asks for nothing else.
    public var email: String?
    public var selection: [String]

    public init(host: String, code: String, review: MemberReview, knownAs: String, email: String? = nil) {
        self.host = host
        self.code = code
        invitation = review.invitation
        self.knownAs = knownAs
        self.email = review.invitation.asksForEmail ? email : nil
        selection = review.selection
    }

    public static func load(from file: URL) -> MemberApplication? {
        guard case .data(let data) = ProtectedStateFile.read(file) else { return nil }
        return try? JSONDecoder.puls.decode(MemberApplication.self, from: data)
    }

    public func save(to file: URL) throws {
        ProtectedStateFile.prepareDirectory(file.deletingLastPathComponent())
        try ProtectedStateFile.write(JSONEncoder.puls.encode(self), to: file)
    }
}

/// An invitation on screen, with what the person switched off, and what the
/// screen says about it.
public struct MemberReview: Sendable, Equatable {
    public let invitation: MemberInvitation
    private var declined: Set<String>

    /// - Parameter selection: the items left on in an earlier try.
    public init(_ invitation: MemberInvitation, selection: [String]? = nil) {
        self.invitation = invitation
        declined = selection.map { on in
            Set(invitation.collection.items.filter { $0.optional && !on.contains($0.key) }.map(\.key))
        } ?? []
    }

    public var business: String { invitation.business.name }

    // MARK: - What they get

    /// The item's switch: nil for one the invitation needs, or that this iPhone
    /// does not have.
    public func isOn(_ item: MemberInvitation.Item) -> Bool? {
        item.optional && item.isAvailable && !isRouteWithoutWorkouts(item) ? !declined.contains(item.key) : nil
    }

    public mutating func set(_ item: MemberInvitation.Item, on: Bool) {
        guard item.optional else { return }
        if on { declined.remove(item.key) } else { declined.insert(item.key) }
    }

    private func isRouteWithoutWorkouts(_ item: MemberInvitation.Item) -> Bool {
        item.key == MemberInvitation.routes && declined.contains(HealthTypeCatalog.workoutIdentifier)
    }

    public var selection: [String] {
        invitation.collection.items
            .filter { $0.isAvailable && !declined.contains($0.key) && !isRouteWithoutWorkouts($0) }.map(\.key)
    }

    public var setup: SetupSelection { invitation.setup(for: selection) }

    // MARK: - Whether it can continue

    /// Nil inside the business's plan, which covers all of it.
    private func limit(_ policy: SyncAccessPolicy) -> SyncAccessPolicy? { invitation.covered ? nil : policy }

    /// How many types have to go before the person's own plan allows the rest.
    public func typesOverLimit(_ policy: SyncAccessPolicy) -> Int {
        limit(policy)?.maximumTypes.map { max(0, setup.typeIdentifiers.count - $0) } ?? 0
    }

    public func canContinue(_ policy: SyncAccessPolicy) -> Bool {
        !setup.typeIdentifiers.isEmpty && typesOverLimit(policy) == 0
    }

    /// The first day that is sent. Nil for everything there is.
    public func start(_ policy: SyncAccessPolicy, now: Date = Date()) -> Date? {
        [invitation.collection.historyStart, limit(policy)?.earliestDate(now: now)].compactMap { $0 }.max()
    }

    /// Whether the person's own plan makes it start later than was asked for.
    public func isShortened(_ policy: SyncAccessPolicy, now: Date = Date()) -> Bool {
        start(policy, now: now) != invitation.collection.historyStart
    }

    // MARK: - What it says

    /// Above Continue, always on screen with it.
    public var agreement: String {
        SetupLinkReview.agreement(with: business, "which")
    }

    /// What PulsHealth itself knows of the person.
    private var keptNote: String {
        if invitation.asksForCode {
            return String(
                localized: "To show \(business) who is connected, PulsHealth keeps your code, an ID, which items you send, when and how much, and this iPhone’s app and iOS version.",
                bundle: .module, comment: "The placeholder is the name of a business.")
        }
        if invitation.asksForEmail, invitation.asksForName {
            return String(
                localized: "To show \(business) who is connected, PulsHealth keeps your name and email, an ID, which items you send, when and how much, and this iPhone’s app and iOS version.",
                bundle: .module, comment: "The placeholder is the name of a business.")
        }
        if invitation.asksForEmail {
            return String(
                localized: "To show \(business) who is connected, PulsHealth keeps your email, an ID, which items you send, when and how much, and this iPhone’s app and iOS version.",
                bundle: .module, comment: "The placeholder is the name of a business.")
        }
        if invitation.asksName == true {
            return String(
                localized: "To show \(business) who is connected, PulsHealth keeps your name, an ID, which items you send, when and how much, and this iPhone’s app and iOS version.",
                bundle: .module, comment: "The placeholder is the name of a business.")
        }
        return String(
            localized: "To show \(business) who is connected, PulsHealth keeps your name or email, an ID, which items you send, when and how much, and this iPhone’s app and iOS version.",
            bundle: .module, comment: "The placeholder is the name of a business.")
    }

    public var privacyNotes: [String] {
        [
            String(
                localized: "The items you chose go straight from this iPhone to \(business)’s server, \(invitation.collection.server). PulsHealth never receives your readings.",
                bundle: .module, comment: "The name of a business, then its server’s address."),
            String(
                localized: "\(business) is responsible for your data and decides how it is used.", bundle: .module,
                comment: "The placeholder is the name of a business."),
            keptNote,
            String(
                localized: "Readings carry the name of the app or device that recorded them, such as the name you gave your Apple Watch.",
                bundle: .module),
            invitation.isOnce
                ? String(
                    localized: "This is one copy. PulsHealth can’t take it back, so ask \(business) to delete it.", bundle: .module,
                    comment: "The placeholder is the name of a business.")
                : String(
                    localized: "You can leave at any time, which stops new data. PulsHealth can’t take back what was sent, so ask \(business) to delete it.",
                    bundle: .module, comment: "The placeholder is the name of a business."),
        ]
    }
}

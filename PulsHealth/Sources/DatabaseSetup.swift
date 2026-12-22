import Foundation
import PulsHealthSync

/// Where Connections → Database sends the data: the two choices at the top of the
/// screen.
enum DatabaseDestination: Hashable {
    /// The developer's hosted database, paired by signing in
    /// (`PulsHealthDatabase`).
    case pulsHealth
    /// One the person runs, paired with its code or typed in.
    case own
}

/// Connections → Database's state and decisions, kept out of the view so they can
/// be tested (`DatabaseSetupTests`): what the screen starts from, which
/// fields it commits and which server they lead to.
struct DatabaseSetup: Equatable {
    /// The choice at the top. Nil until one is made on an install with no
    /// database: the screen asks rather than picking for the person.
    var destination: DatabaseDestination?
    /// Your own database's fields.
    var own: ServerFieldsDraft
    /// The pairing code the PulsHealth sign-in sheet handed back this visit.
    private(set) var signedIn: ServerFieldsDraft?

    /// Starts from the *applied* configuration, what is actually syncing, not
    /// the staged draft, whose values may never have been applied. Starting
    /// from those would show one server while another keeps syncing, and
    /// saving would commit them unseen.
    ///
    /// Your own database's fields never start with the PulsHealth database's
    /// URL and token in them.
    ///
    /// `preferred` is the choice the person already made before arriving. It
    /// applies to a new connection, where the screen would otherwise ask.
    init(applied: SyncConfiguration, scanOnArrival: Bool = false, preferred: DatabaseDestination? = nil) {
        if PulsHealthDatabase.isSignedIn(applied) {
            destination = .pulsHealth
            own = ServerFieldsDraft()
        } else {
            destination = applied.serverURL != nil || scanOnArrival ? .own : preferred
            own = ServerFieldsDraft(configuration: applied)
        }
    }

    /// Returns whether the choice changed.
    @discardableResult
    mutating func choose(_ choice: DatabaseDestination) -> Bool {
        guard destination != choice else { return false }
        destination = choice
        return true
    }

    /// A pairing code scanned, pasted, typed into the URL field or accepted as
    /// a link: always your own database's, whatever it points at — only the
    /// sign-in sheet can say a code came from a PulsHealth account.
    mutating func receivePairing(_ payload: PairingPayload) {
        destination = .own
        own.fill(from: payload)
    }

    /// The pairing code the PulsHealth sign-in sheet handed back. Returns
    /// false when its database is not under the viewer's domain
    /// (`PulsHealthDatabase.domain`): any page the sheet reached could have
    /// sent a `puls://pair` link, so such a code is taken as an ordinary
    /// pairing code for your own database instead — filled in and shown with
    /// its host, never called the PulsHealth database.
    @discardableResult
    mutating func receiveSignIn(_ payload: PairingPayload) -> Bool {
        var draft = ServerFieldsDraft()
        guard draft.fill(fromSignIn: payload, domain: PulsHealthDatabase.domain) else {
            receivePairing(payload)
            return false
        }
        signedIn = draft
        destination = .pulsHealth
        return true
    }

    /// The database a sign-in's code points at, `host[:port][/path]`, shown
    /// with it: the person sees where it leads before applying it.
    var signedInDatabaseLabel: String? {
        Self.databaseLabel(signedIn?.validatedURL)
    }

    /// `host[:port][/path]` for a database URL, the way the screen names a
    /// database — the PulsHealth one included, so its label always says
    /// where the data goes.
    static func databaseLabel(_ url: URL?) -> String? {
        url.flatMap { ServerIdentity(url: $0, userID: "")?.serverLabel }
    }

    /// The fields the current choice would test and commit.
    var fieldsForChoice: ServerFieldsDraft? {
        switch destination {
        case .pulsHealth: signedIn
        case .own: own
        case nil: nil
        }
    }

    /// The server and user the current choice's fields lead to, once they are
    /// written into `configuration`. Works on copies: asking must not use up a
    /// paired user ID. Nil when there is nothing to connect to yet.
    func identity(in configuration: SyncConfiguration) -> ServerIdentity? {
        var (copy, configuration) = (self, configuration)
        guard copy.commit(to: &configuration) else { return nil }
        return ServerIdentity(configuration: configuration)
    }

    /// Continue / Save changes: writes the current choice's fields into
    /// the configuration draft. False, and nothing written, when the choice has
    /// nothing to commit (none made, or no sign-in yet).
    mutating func commit(to configuration: inout SyncConfiguration) -> Bool {
        switch destination {
        case .pulsHealth:
            guard var draft = signedIn else { return false }
            draft.commit(to: &configuration)
            // The paired user ID is in the configuration draft now; holding on
            // to it would overwrite a later edit on the Profile page.
            draft.markCommitted()
            signedIn = draft
        case .own:
            own.commit(to: &configuration)
            own.markCommitted()
        case nil:
            return false
        }
        return true
    }

    /// A new destination starts with an explicit, empty selection rather than
    /// inheriting the active connection's health data choices and history.
    mutating func commitNewConnection(to configuration: inout SyncConfiguration) -> Bool {
        guard commit(to: &configuration) else { return false }
        configuration.enabledTypes = []
        configuration.aggregates = []
        configuration.startDate = SyncConfiguration().startDate
        return true
    }
}

/// A test result belongs to the exact fields tested. Editing them invalidates
/// both a displayed result and a still-running request, including edit/revert.
struct DatabaseConnectionTest {
    private(set) var result: ConnectionTestResult?
    private(set) var running = false
    private var fields: ServerFieldsDraft?
    private var generation = 0

    mutating func begin(for fields: ServerFieldsDraft) -> Int {
        generation += 1
        self.fields = fields
        result = nil
        running = true
        return generation
    }

    mutating func invalidate(for fields: ServerFieldsDraft?) {
        guard self.fields != fields else { return }
        cancel()
    }

    mutating func cancel() {
        generation += 1
        fields = nil
        result = nil
        running = false
    }

    mutating func finish(_ result: ConnectionTestResult, run: Int) {
        guard generation == run else { return }
        self.result = result
        running = false
    }
}

import Foundation

/// What the app has to say before a pairing *link* is allowed anywhere near the
/// server fields.
///
/// A code scanned or pasted inside the app is something the user went and did.
/// A `puls://pair?…` link is not: any web page, message or other app can fire
/// one, and its whole purpose is to say where this phone's health data should
/// go. So a link never fills anything on its own — the app shows this
/// confirmation first, naming the host the link points at, and it says so when
/// accepting would replace the key of a server already in use or lead to a
/// connection that is not encrypted.
///
/// Pure on purpose: the decision and its wording are here, away from SwiftUI,
/// so they can be tested.
public struct PairingConfirmation: Sendable, Equatable {
    /// How the link's server relates to the ones the app syncs to now.
    public enum Effect: Sendable, Equatable {
        /// No server is configured; this would be the first.
        case firstServer
        /// The link names a server already in use, for the same user:
        /// accepting replaces its saved token.
        case sameServer
        /// It becomes one more connection. The others stay as they are.
        case anotherServer
        /// One more connection too, to a server already in use as another user.
        case anotherUser
    }

    /// Which screen will receive the values, because what "accept" leads to
    /// differs and the prompt must not promise the wrong thing.
    public enum Destination: Sendable, Equatable {
        /// The first-run flow's server step. Nothing is applied until its last step.
        case onboarding
        /// Connections → Database. Nothing is applied until the person says so
        /// there.
        case settings
    }

    /// `host[:port][/path]` of the server the link points at — the same label
    /// the server-change prompt and the log use.
    public let serverLabel: String
    public let effect: Effect
    /// Plain `http://`. `PairingPayload.parse` only lets that through for a
    /// local-network host, but "local" is not "trusted" on someone else's Wi-Fi.
    public let isUnencrypted: Bool
    public let destination: Destination

    /// - Parameter connected: the *applied* servers, where data goes today, not
    ///   a half-typed draft.
    public init(payload: PairingPayload, connected: [ServerIdentity], destination: Destination) {
        let target = ServerIdentity(url: payload.serverURL, userID: payload.userID)
        serverLabel = target?.serverLabel ?? payload.serverURL.absoluteString
        isUnencrypted = payload.serverURL.scheme?.lowercased() == "http"
        self.destination = destination

        effect = connected.isEmpty ? .firstServer
            : target.map(connected.contains) == true ? .sameServer
            : connected.contains { $0.serverLabel == target?.serverLabel } ? .anotherUser : .anotherServer
    }

    /// Names the host: the one fact the user has to check.
    public var title: String { "Pair with \(serverLabel)?" }

    /// Neutral, and not the default — the prompt's Cancel carries the cancel
    /// role, which is the button iOS emphasizes.
    public var confirmTitle: String { "Continue" }

    public var message: String {
        var paragraphs = [
            "A link asked PulsHealth to send your health data to this server. "
                + "Continue only if the link came from your own server."
        ]
        switch effect {
        case .firstServer:
            break
        case .sameServer:
            paragraphs.append("You already sync to this server. Pairing again replaces its saved token.")
        case .anotherServer:
            paragraphs.append("It is added to your connections. The others stay as they are.")
        case .anotherUser:
            paragraphs.append("You already send to this server as a different user. " + Self.storedOnce)
        }
        if isUnencrypted {
            paragraphs.append(
                "The link uses plain http://, so the connection is not encrypted. "
                    + "Use it only on a network you trust.")
        }
        switch destination {
        case .onboarding:
            paragraphs.append(
                "The details are filled in and the connection is tested. "
                    + "Nothing is sent until you finish setup.")
        case .settings:
            paragraphs.append(
                "The details are filled in and the connection is tested. "
                    + (effect == .sameServer
                        ? "Nothing changes until you tap Save changes."
                        : "Nothing is sent until you choose the data and tap Apply."))
        }
        return paragraphs.joined(separator: "\n\n")
    }

    /// What two connections from one iPhone to one server come to: the server
    /// keeps a sample under its HealthKit ID, for the user it came from first.
    public static let storedOnce =
        "The server keeps each reading only once, so neither connection would have everything."

    // MARK: - A link that cannot be used

    /// Title for a `puls://` link that did not parse. Deliberately unalarming:
    /// the usual cause is a truncated or stale link, not an attack, and either
    /// way nothing happened.
    public static let rejectionTitle = "This Link Can’t Be Used"

    public static func rejectionMessage(for failure: PairingPayload.Failure) -> String {
        let reason: String
        switch failure {
        case .notAPairingCode:
            // The scanner's wording ("scan the QR code…") is wrong for a link.
            reason = "It is not a PulsHealth pairing link."
        default:
            reason = failure.errorDescription ?? "It could not be read."
        }
        return reason + "\n\nNothing was changed. You can still scan the pairing code "
            + "or enter the server’s details by hand under Connections → Add a connection → Your server."
    }
}

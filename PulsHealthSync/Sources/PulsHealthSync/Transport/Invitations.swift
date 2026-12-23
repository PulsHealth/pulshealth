import Foundation

/// What a new link holds besides the address and the data. The server says it
/// once and keeps only a hash of the token.
public struct InvitationCredential: Codable, Sendable, Equatable {
    public var userID: String
    public var token: String

    public init(userID: String, token: String) {
        self.userID = userID
        self.token = token
    }
}

extension ServerAPIClient {
    /// Has the server make a user and a token for someone who is asked for
    /// their data.
    public func invite() async throws -> InvitationCredential {
        var request = makeRequest(path: "v1/invitations", query: [:])
        request.httpMethod = "POST"
        return try await send(request)
    }
}

extension PairingPayload {
    /// The setup link to send to someone (`docs/setup-links.md`), or nil when
    /// it would name no data.
    public var setupLink: URL? { webLink(page: "setup", dates: []) }

    /// The same for one copy of fixed days, `yyyy-MM-dd`, both included.
    public func oneTimeLink(firstDay: String, lastDay: String) -> URL? {
        webLink(page: OneTimeLink.host, dates: [("from", firstDay), ("to", lastDay)])
    }

    /// Everything secret follows the `#`, which a browser does not send to the
    /// site.
    private func webLink(page: String, dates: [(String, String)]) -> URL? {
        guard let selection, !selection.typeIdentifiers.isEmpty else { return nil }
        let workouts = [
            selection.includesEnhancedWorkouts ? "enhanced" : nil, selection.includesRoutes ? "routes" : nil,
        ].compactMap(\.self)
        let items: [(String, String)] = [
            ("url", serverURL.absoluteString), ("token", token), ("user", userID),
            ("types", selection.rawTypes.sorted().joined(separator: ",")),
            ("daily", selection.dailyTypes.sorted().joined(separator: ",")),
            ("aggregates", selection.aggregates.map(\.text).sorted().joined(separator: ",")),
            ("workouts", workouts.joined(separator: ",")),
            ("name", name ?? ""), ("message", message ?? ""),
        ] + dates
        // ASCII only: CharacterSet.alphanumerics would let accents through.
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~,")
        let fragment = items.filter { !$0.1.isEmpty }
            .map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: plain) ?? "")" }
            .joined(separator: "&")
        return URL(string: "https://pulshealth.com/\(page)/#\(fragment)")
    }
}

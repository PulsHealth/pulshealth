import Foundation

/// Someone the owner of a server invited to send data to it, from
/// `GET /v1/invitations`. Each is a user of their own on the server.
public struct Invitation: Codable, Sendable, Equatable, Identifiable {
    public var userID: String
    /// What the owner called them; empty when they typed nothing.
    public var name: String
    public var createdAt: Date
    /// When their first data arrived, over any of their links.
    public var joinedAt: Date?
    public var lastDataAt: Date?
    /// Set while no link of theirs works.
    public var stoppedAt: Date?

    public var id: String { userID }

    public init(
        userID: String, name: String, createdAt: Date, joinedAt: Date? = nil, lastDataAt: Date? = nil,
        stoppedAt: Date? = nil
    ) {
        self.userID = userID
        self.name = name
        self.createdAt = createdAt
        self.joinedAt = joinedAt
        self.lastDataAt = lastDataAt
        self.stoppedAt = stoppedAt
    }
}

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
    public func invitations() async throws -> [Invitation] {
        struct Response: Decodable { var invitations: [Invitation] }
        let response: Response = try await send(makeRequest(path: "v1/invitations", query: [:]))
        return response.invitations
    }

    public func invite(name: String) async throws -> InvitationCredential {
        var request = makeRequest(path: "v1/invitations", query: [:])
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["name": name])
        return try await send(request)
    }

    /// A new link for the same person. Their old one stops working.
    public func renewInvitation(userID: String) async throws -> InvitationCredential {
        var request = makeRequest(path: "v1/invitations/\(userID)/link", query: [:])
        request.httpMethod = "POST"
        return try await send(request)
    }

    /// Refuses their phone from now on. What it sent stays.
    public func stopInvitation(userID: String) async throws {
        var request = makeRequest(path: "v1/invitations/\(userID)", query: [:])
        request.httpMethod = "DELETE"
        try await response(to: request)
    }
}

extension PairingPayload {
    /// The setup link to send to someone (`docs/setup-links.md`), or nil when
    /// it would name no data. Everything secret follows the `#`, which a
    /// browser does not send to the site.
    public var setupLink: URL? {
        guard let selection, !selection.typeIdentifiers.isEmpty else { return nil }
        let workouts = [
            selection.includesEnhancedWorkouts ? "enhanced" : nil, selection.includesRoutes ? "routes" : nil,
        ].compactMap(\.self)
        let items: [(String, String)] = [
            ("url", serverURL.absoluteString), ("token", token), ("user", userID),
            ("types", selection.rawTypes.sorted().joined(separator: ",")),
            ("daily", selection.dailyTypes.sorted().joined(separator: ",")),
            ("workouts", workouts.joined(separator: ",")),
        ]
        // ASCII only: CharacterSet.alphanumerics would let accents through.
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~,")
        let fragment = items.filter { !$0.1.isEmpty }
            .map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: plain) ?? "")" }
            .joined(separator: "&")
        return URL(string: "https://pulshealth.com/setup/#" + fragment)
    }
}

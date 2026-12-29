import Foundation

/// The PulsHealth server's side of a connection to a business: reading an
/// invitation, joining, checking in, pausing and leaving. No reading goes
/// through here; those go to the business's own server.
public struct MemberClient: Sendable {
    public enum Failure: LocalizedFailure, Equatable {
        /// The server said no. `code` is one of `docs/business.md`'s, and
        /// `message` its own words, or ours in the phone's language.
        case refused(status: Int, code: String, message: String)
        /// The business's plan ended. For a month the answer still says where
        /// its server is, in case the token changed while this phone was away.
        case planEnded(MemberConnection?)
        case unreachable

        public var text: LocalizedStringResource {
            switch self {
            case .refused(_, _, let message): .verbatim(message)
            case .planEnded: LocalizedStringResource("This invitation is no longer open. Ask for a new one.", bundle: .package)
            case .unreachable:
                LocalizedStringResource("PulsHealth can’t be reached. Check the connection and try again.", bundle: .package)
            }
        }

        var code: String? { if case .refused(_, let code, _) = self { code } else { nil } }
    }

    public enum Change: String, Codable, Sendable { case pause, resume, leave }

    struct JoinRequest: Encodable {
        var installId: UUID
        var consentVersion: String
        var adult: Bool
        var name: String?
        var email: String?
        var code: String?
        var selection: [String]
        /// Asked for, and not on this iPhone.
        var unavailable: [String]?
    }

    struct Joined: Decodable { var memberToken: String }

    let base: String
    let session: URLSession

    /// - Parameter scheme: `http` only for a demo on the same machine.
    public init(host: String, scheme: String = "https", configuration: URLSessionConfiguration = .ephemeral) {
        base = "\(scheme)://\(host)"
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 30
        // A redirect would carry the member token to wherever it points.
        session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    public func invitation(_ code: String) async throws -> MemberInvitation {
        try await call("GET", "join/\(code)")
    }

    /// The businesses and studies that chose to be listed. Asked without any
    /// token or ID. None from a server that has no list yet.
    public func openInvitations() async throws -> [OpenInvitation] {
        struct List: Decodable { var open: [OpenInvitation] }
        do {
            let list: List = try await call("GET", "open", timeout: 15)
            return Array(list.open.prefix(50))
        } catch Failure.refused(status: 404, code: _, message: _) { return [] }
    }

    func join(_ code: String, _ request: JoinRequest) async throws -> (token: String, connection: MemberConnection) {
        let answer = try await data("POST", "join/\(code)", body: JSONEncoder.puls.encode(request))
        return (try Self.decode(Joined.self, answer).memberToken, try Self.decode(MemberConnection.self, answer))
    }

    func connection(token: String, timeout: TimeInterval? = nil) async throws -> MemberConnection {
        try await call("GET", "connection", token: token, timeout: timeout)
    }

    func checkIn(_ checkIn: MemberCheckIn, token: String) async throws -> MemberConnection {
        try await call("POST", "connection", token: token, body: JSONEncoder.puls.encode(checkIn))
    }

    func change(_ change: Change, token: String) async throws -> MemberConnection {
        try await call("POST", "connection/\(change.rawValue)", token: token)
    }

    func select(_ selection: [String], token: String) async throws -> MemberConnection {
        try await call(
            "POST", "connection/selection", token: token, body: JSONEncoder.puls.encode(["selection": selection]))
    }

    func inbox(token: String) async throws -> MemberInbox {
        try await call("GET", "connection/inbox", token: token)
    }

    /// - Parameter selection: the items the person says yes to. None is a no.
    func answer(request id: String, selection: [String], token: String) async throws -> MemberConnection {
        struct Reply: Encodable { var id: String; var accept: Bool; var selection: [String] }
        return try await call("POST", "connection/request", token: token, body: JSONEncoder.puls.encode(
            Reply(id: id, accept: !selection.isEmpty, selection: selection)))
    }

    /// That a round was answered, and never what with.
    func answered(_ answers: SurveyAnswers, token: String) async throws -> MemberConnection {
        struct Note: Encodable { var round: String; var answeredAt: Date }
        return try await call("POST", "connection/surveys/\(answers.survey)/done", token: token, body: JSONEncoder.wholeMilliseconds.encode(
            Note(round: answers.round, answeredAt: answers.answeredAt)))
    }

    private func call<Answer: Decodable>(
        _ method: String, _ path: String, token: String? = nil, body: Data? = nil, timeout: TimeInterval? = nil
    ) async throws -> Answer {
        try Self.decode(Answer.self, await data(method, path, token: token, body: body, timeout: timeout))
    }

    private static func decode<Answer: Decodable>(_ type: Answer.Type, _ data: Data) throws -> Answer {
        do { return try JSONDecoder.puls.decode(type, from: data) }
        catch {
            throw Failure.refused(
                status: 200, code: "unreadable",
                message: String(localized: "PulsHealth needs an update to open this.", bundle: .module))
        }
    }

    private func data(
        _ method: String, _ path: String, token: String? = nil, body: Data? = nil, timeout: TimeInterval? = nil
    ) async throws -> Data {
        guard let url = URL(string: "\(base)/v1/\(path)") else { throw Failure.unreachable }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        if let timeout { request.timeoutInterval = timeout }
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let answer: Data
        let response: URLResponse
        do { (answer, response) = try await session.data(for: request) } catch {
            if Task.isCancelled { throw CancellationError() }
            throw Failure.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw Failure.unreachable }
        guard (200..<300).contains(http.statusCode) else {
            struct Refusal: Decodable { var error: String; var message: String?; var connection: MemberConnection? }
            let refusal = try? JSONDecoder.puls.decode(Refusal.self, from: answer)
            // A page from something in between is not an answer.
            guard let refusal, http.statusCode != 429, http.statusCode < 500 else { throw Failure.unreachable }
            if http.statusCode == 410, refusal.error == "ended" { throw Failure.planEnded(refusal.connection) }
            throw Failure.refused(
                status: http.statusCode, code: refusal.error,
                message: refusal.message.map { String($0.prefix(300)) }
                    ?? String(localized: "That didn’t work. Try again later.", bundle: .module))
        }
        return answer
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) { completionHandler(nil) }
    }
}

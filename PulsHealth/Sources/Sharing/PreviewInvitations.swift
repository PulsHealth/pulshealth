#if DEBUG && targetEnvironment(simulator)
import SwiftUI
import PulsHealthSync

/// A made-up server with made-up people, to test and look at the invitation
/// screens without one: `-PulsPreviewInvitations YES`. It answers in place of
/// the network, and nothing is synced.
final class PreviewInvitations: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var people: [[String: Any]] = []

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PreviewInvitations.self]
        return URLSession(configuration: configuration)
    }

    private static func ms(_ secondsAgo: Double) -> Int64 { Int64((Date().timeIntervalSince1970 - secondsAgo) * 1000) }

    static func reset() {
        lock.withLock {
            people = [[
                "userID": "5ea4d000-0000-4000-8000-000000000001", "name": "Alex", "createdAt": ms(86_400 * 9),
                "joinedAt": ms(86_400 * 9), "lastDataAt": ms(300),
            ]]
        }
    }

    private static func answer(_ method: String, _ path: String, _ body: [String: Any]) -> (Int, Any?) {
        lock.withLock {
            let parts = path.split(separator: "/").map(String.init)
            let index = parts.count > 2 ? people.firstIndex { $0["userID"] as? String == parts[2] } : nil
            func credential(_ user: String) -> [String: Any] { ["userID": user, "token": String(repeating: "0", count: 64)] }
            switch (method, parts.count) {
            case ("GET", 2): return (200, ["invitations": people])
            case ("POST", 2):
                let user = UUID().uuidString.lowercased()
                people.append(["userID": user, "name": body["name"] as? String ?? "", "createdAt": ms(0)])
                return (201, credential(user))
            case ("POST", 4) where index != nil:
                people[index!]["stoppedAt"] = nil
                return (200, credential(parts[2]))
            case ("DELETE", 3) where index != nil:
                if people[index!]["joinedAt"] == nil { people.remove(at: index!) } else { people[index!]["stoppedAt"] = ms(0) }
                return (204, nil)
            default: return (404, ["error": "no such invitation"])
            }
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4_096)
            while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer.prefix(count)) }
            stream.close()
        }
        let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        let (status, answer) = Self.answer(request.httpMethod ?? "GET", request.url!.path, body)
        client?.urlProtocol(
            self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!,
            cacheStoragePolicy: .notAllowed)
        if let answer, let json = try? JSONSerialization.data(withJSONObject: answer) { client?.urlProtocol(self, didLoad: json) }
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// The page of a server that lets its owner invite.
struct InvitationsPreview: View {
    private struct Capabilities: ServerCapabilitiesReading {
        func serverCapabilities() async throws -> ServerCapabilities {
            ServerCapabilities(protocolVersions: [1], features: ["batches", "invitations"])
        }
    }

    @State private var model: AppModel?
    @State private var path: [SyncRoute] = []

    var body: some View {
        if let model {
            NavigationStack(path: $path) {
                SyncView(path: $path)
                    .navigationDestination(for: SyncRoute.self) { ConnectionRouteView(route: $0, path: $path) }
            }
            .environment(model)
        } else {
            ProgressView().task { model = await Self.makeModel() }
        }
    }

    private static func makeModel() async -> AppModel {
        PreviewInvitations.reset()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("puls-preview-\(UUID())", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let tokens = InMemoryTokenStore(token: "preview")
        let store = SyncStateStore(directory: directory, tokenStore: tokens)
        await store.setConfiguration(SyncConfiguration(
            enabledTypes: TypePresets.common, serverURL: URL(string: "https://puls.home.example"), authToken: "preview"))
        let engine = HealthSyncEngine(
            store: store, eventLog: SyncEventLog(directory: directory), wakeLog: WakeLog(directory: directory))
        let model = AppModel(
            engine: engine, storage: ServerStorage(directory: directory.appendingPathComponent("servers"), tokenStore: tokens),
            capabilitiesReader: Capabilities(), subscriptions: SubscriptionStore(entitlementReader: { true }, productReader: { [] }))
        // Never started, so nothing is synced and no permission is asked for.
        _ = await model.subscriptions.currentPolicy()
        await model.server.load()
        await model.server.refresh()
        model.server.invitationSession = PreviewInvitations.session()
        await model.server.refreshServerCapabilities()
        return model
    }
}
#endif

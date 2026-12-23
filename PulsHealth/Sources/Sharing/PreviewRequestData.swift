#if DEBUG && targetEnvironment(simulator)
import SwiftUI
import PulsHealthSync

/// Answers `POST /v1/invitations` in place of the network, with a made-up key.
final class PreviewInvitations: URLProtocol, @unchecked Sendable {
    static let token = String(repeating: "0", count: 64)
    static let userID = "5ea4d000-0000-4000-8000-000000000001"

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PreviewInvitations.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let isAsked = request.httpMethod == "POST" && request.url?.path == "/v1/invitations"
        client?.urlProtocol(
            self, didReceive: HTTPURLResponse(
                url: request.url!, statusCode: isAsked ? 201 : 404, httpVersion: nil, headerFields: nil)!,
            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"userID":"\#(Self.userID)","token":"\#(Self.token)"}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// Settings of someone whose made-up server lets them ask others for data, to
/// test and look at the screens: `-PulsPreviewRequestData YES`. Nothing is synced.
struct RequestDataPreview: View {
    private struct Capabilities: ServerCapabilitiesReading {
        func serverCapabilities() async throws -> ServerCapabilities {
            ServerCapabilities(protocolVersions: [1], features: ["batches", "invitations"])
        }
    }

    @State private var model: AppModel?

    var body: some View {
        if let model {
            NavigationStack { SettingsView() }.environment(model)
        } else {
            ProgressView().task { model = await Self.makeModel() }
        }
    }

    private static func makeModel() async -> AppModel {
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

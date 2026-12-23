import Foundation
import Testing
@testable import PulsHealthSync

@Suite struct InvitationTests {
    private let steps = "HKQuantityTypeIdentifierStepCount"
    private let weight = "HKQuantityTypeIdentifierBodyMass"
    private let workouts = HealthTypeCatalog.workoutIdentifier
    private let user = "5ea4d000-0000-4000-8000-000000000001"

    private func client(_ handler: @escaping MockURLProtocol.Handler) -> ServerAPIClient {
        let host = "\(UUID().uuidString.lowercased()).test"
        MockURLProtocol.register(host: host, handler)
        return ServerAPIClient(
            baseURL: URL(string: "https://\(host)")!, authToken: "secret", session: MockURLProtocol.session())
    }

    @Test func asksTheServerForEachStep() async throws {
        let recorder = RequestRecorder()
        let client = client { recorded in
            recorder.append(recorded)
            switch recorded.request.httpMethod {
            case "GET":
                return .http(200, Data("""
                    {"invitations":[{"userID":"\(user)","name":"Alex","createdAt":1718000000000,\
                    "joinedAt":null,"lastDataAt":null,"stoppedAt":null}]}
                    """.utf8))
            case "DELETE": return .http(204, Data())
            default: return .http(201, Data(#"{"userID":"\#(user)","token":"t"}"#.utf8))
            }
        }
        #expect(try await client.invitations() == [
            Invitation(userID: user, name: "Alex", createdAt: Date(timeIntervalSince1970: 1_718_000_000)),
        ])
        #expect(try await client.invite(name: "Alex") == InvitationCredential(userID: user, token: "t"))
        #expect(try await client.renewInvitation(userID: user).token == "t")
        try await client.stopInvitation(userID: user)

        #expect(recorder.all.map { "\($0.request.httpMethod ?? "") \($0.request.url?.path ?? "")" } == [
            "GET /v1/invitations", "POST /v1/invitations", "POST /v1/invitations/\(user)/link",
            "DELETE /v1/invitations/\(user)",
        ])
        #expect(recorder.all.allSatisfy { $0.request.value(forHTTPHeaderField: "Authorization") == "Bearer secret" })
        #expect(recorder.all[1].body == Data(#"{"name":"Alex"}"#.utf8))
    }

    @Test func aRefusalIsNotAnotherFailure() {
        #expect(TransportError.isRefusal(TransportError.serverError(status: 401, body: "").localizedDescription))
        #expect(TransportError.isRefusal(TransportError.serverError(status: 403, body: "{}").localizedDescription))
        #expect(!TransportError.isRefusal(TransportError.serverError(status: 500, body: "401").localizedDescription))
        #expect(!TransportError.isRefusal(TransportError.network(URLError(.timedOut)).localizedDescription))
    }

    /// What is sent is what the app on the other phone reads.
    @Test func theLinkReadsBackAsItWasMade() throws {
        let payload = PairingPayload(
            serverURL: try #require(URL(string: "https://puls.home.example:8443/a b".replacingOccurrences(of: " ", with: "%20"))),
            token: "t+/=&#ok", userID: user,
            selection: SetupSelection(
                rawTypes: [workouts, weight], dailyTypes: [steps], includesEnhancedWorkouts: true, includesRoutes: true))
        let link = try #require(payload.setupLink)
        #expect(link.absoluteString.hasPrefix("https://pulshealth.com/setup/#url=https%3A%2F%2F"))
        #expect(link.query() == nil, "a query would be sent to the site")
        #expect(try PairingPayload.parse(link.absoluteString).get() == payload)

        #expect(PairingPayload(serverURL: payload.serverURL, token: "t", userID: user).setupLink == nil)
        #expect(PairingPayload(
            serverURL: payload.serverURL, token: "t", userID: user, selection: SetupSelection()).setupLink == nil)
    }

    @Test func sameAsMineNeverAsksForRoutes() throws {
        var configuration = SyncConfiguration(enabledTypes: [workouts, weight, "gone"])
        configuration.aggregates = [try #require(AggregateConfig.dailyDefault(for: steps))]
        configuration.includeWorkoutEnhancedData = true
        configuration.includeWorkoutRoutes = true
        let mine = SetupSelection(configuration: configuration)
        #expect(mine == SetupSelection(
            rawTypes: [workouts, weight], dailyTypes: [steps], includesEnhancedWorkouts: true))
        #expect(mine.setting(routes: true).includesRoutes)

        // Out and in again is the same; something new is every reading.
        for type in [workouts, weight, steps] {
            let without = mine.setting(type, included: false, usual: mine)
            #expect(!without.typeIdentifiers.contains(type))
            #expect(without.setting(type, included: true, usual: mine).typeIdentifiers == mine.typeIdentifiers)
        }
        #expect(mine.setting(steps, included: false, usual: mine).setting(steps, included: true, usual: mine) == mine)
        #expect(mine.setting(routes: true).setting(workouts, included: false, usual: mine)
            .setting(workouts, included: true, usual: mine) == mine, "routes are asked for each time")
        let sleep = "HKCategoryTypeIdentifierSleepAnalysis"
        #expect(mine.setting(sleep, included: true, usual: mine).rawTypes.contains(sleep))
    }
}

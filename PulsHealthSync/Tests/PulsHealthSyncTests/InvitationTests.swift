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

    @Test func theServerMakesTheKey() async throws {
        let recorder = RequestRecorder()
        let client = client { recorded in
            recorder.append(recorded)
            return .http(201, Data(#"{"userID":"\#(user)","token":"t"}"#.utf8))
        }
        #expect(try await client.invite() == InvitationCredential(userID: user, token: "t"))
        let request = try #require(recorder.all.first?.request)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/v1/invitations")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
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
                rawTypes: [workouts, weight], dailyTypes: [steps],
                aggregates: Set([
                    RequestedAggregate(type: steps, function: .sum, period: .hour, devices: .watch),
                    RequestedAggregate(type: weight, function: .min, period: .month),
                ].compactMap { $0 }),
                includesEnhancedWorkouts: true, includesRoutes: true),
            name: "Søren & Co", message: "50% done? See #1 + 2.")
        let link = try #require(payload.setupLink)
        #expect(link.absoluteString.hasPrefix("https://pulshealth.com/setup/#url=https%3A%2F%2F"))
        #expect(link.query() == nil, "a query would be sent to the site")
        #expect(try PairingPayload.parse(link.absoluteString).get() == payload)

        #expect(PairingPayload(serverURL: payload.serverURL, token: "t", userID: user).setupLink == nil)
        #expect(PairingPayload(
            serverURL: payload.serverURL, token: "t", userID: user, selection: SetupSelection()).setupLink == nil)
    }

    @Test func aLinkForOneCopyReadsBackToo() throws {
        let payload = PairingPayload(
            serverURL: try #require(URL(string: "https://puls.home.example")), token: "t", userID: user,
            selection: SetupSelection(rawTypes: [weight]), name: "Sam", message: "Hi")
        let url = try #require(payload.oneTimeLink(firstDay: "2026-11-01", lastDay: "2026-11-30"))
        #expect(url.absoluteString.hasPrefix("https://pulshealth.com/once/#"))
        let link = try OneTimeLink.parse(url.absoluteString).get()
        #expect(link.payload.name == "Sam")
        #expect(link.payload.message == "Hi")
        #expect(OneTimeReview(link: link)?.title == "Send a copy of your data to Sam?")
        // Not a pairing: an ordinary reader must not start a sync from it.
        #expect(throws: (any Error).self) { try PairingPayload.parse(url.absoluteString).get() }
    }

    /// A server keeps a link to the first device that used it.
    @Test func aPhoneIsTheSameDeviceEachTimeItOpensALink() {
        let first = OneTimeSender.deviceID(phoneID: "phone", token: "a")
        #expect(first == OneTimeSender.deviceID(phoneID: "phone", token: "a"))
        #expect(first != OneTimeSender.deviceID(phoneID: "other", token: "a"))
        #expect(first != OneTimeSender.deviceID(phoneID: "phone", token: "b"))
    }

    /// Whoever makes a link can write anything in it.
    @Test func aLinksWordsAreCutToOnePlainLine() throws {
        func payload(_ items: String) throws -> PairingPayload {
            try PairingPayload.parse("puls://pair?url=https%3A%2F%2Fa.test&token=t&user=\(user)&types=\(steps)\(items)").get()
        }
        #expect(try payload("").name == nil)
        #expect(try payload("&name=%20%0A&message=").name == nil)
        #expect(try payload("&name=Sam%0A%0ASmith").name == "Sam Smith")
        #expect(try payload("&name=S%E2%80%AEam%E2%80%8B").name == "Sam")
        #expect(try payload("&name=" + String(repeating: "a", count: 500)).name?.count == LinkText.nameLimit)
        #expect(try payload("&message=" + String(repeating: "a", count: 500)).message?.count == LinkText.messageLimit)
        let accents = "e" + String(repeating: "%CC%81", count: 500)
        #expect(try payload("&name=" + accents).name?.unicodeScalars.count == LinkText.nameLimit)

        let review = try #require(SetupLinkReview(payload: payload("&name=Sam"), connections: []))
        #expect(review.title == "Send your data to Sam?")
        #expect(review.serverLabel == "a.test")
        #expect(try SetupLinkReview(payload: payload(""), connections: [])?.title == "Send your data to this server?")
    }
}

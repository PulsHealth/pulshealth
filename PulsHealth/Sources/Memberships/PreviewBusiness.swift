#if DEBUG && targetEnvironment(simulator)
import Foundation
import PulsHealthSync

/// A made-up gym and a made-up sleep study, to test and look at the invitation
/// and connection screens without a server. It answers in place of the network,
/// and only a client from `client(_:)` asks it: the app uses one when launched
/// with `-PulsPreviewBusiness YES`.
final class PreviewBusiness: URLProtocol {
    static let gym = "puls://join?host=app.pulshealth.com&code=PREVIEWGYM"
    static let study = "puls://join?host=app.pulshealth.com&code=PREVIEWSTUDY"

    private static let lock = NSLock()
    /// What this iPhone shares, once it joined.
    nonisolated(unsafe) private static var selection: [String] = []
    nonisolated(unsafe) private static var agreed: [String] = []
    nonisolated(unsafe) private static var pausedBy: String?
    /// The paths asked for, for a test to look at.
    nonisolated(unsafe) private(set) static var requests: [String] = []
    /// In place of the Keychain, which an unsigned build may not use.
    nonisolated(unsafe) private static var stores: [String: InMemoryTokenStore] = [:]

    static var isInUse: Bool { UserDefaults.standard.bool(forKey: "PulsPreviewBusiness") }

    static func client(_ host: String) -> MemberClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PreviewBusiness.self]
        return MemberClient(host: host, configuration: configuration)
    }

    static func tokens(_ account: String) -> any TokenStore {
        lock.withLock {
            let store = stores[account] ?? InMemoryTokenStore()
            stores[account] = store
            return store
        }
    }

    static var tokenCount: Int { lock.withLock { stores.values.filter { (try? $0.token()) != nil }.count } }

    static func reset() {
        lock.withLock { (selection, agreed, pausedBy, requests, stores) = ([], [], nil, [], [:]) }
    }

    private static func answer(_ method: String, _ path: String, _ body: [String: Any]) -> (Int, [String: Any]) {
        lock.withLock {
            requests.append("\(method) \(path)")
            let parts = path.split(separator: "/")
            if parts.count == 3, parts[1] == "join" {
                guard var invitation = parts[2] == "PREVIEWGYM" ? gymInvitation
                    : parts[2] == "PREVIEWSTUDY" ? studyInvitation : parts[2] == "PREVIEWALL" ? everythingInvitation
                    : parts[2] == "PREVIEWSOME" ? mediumInvitation : nil else {
                    return (404, ["error": "not_found", "message": "That invitation does not exist."])
                }
                guard method == "POST" else { return (200, invitation) }
                selection = body["selection"] as? [String] ?? []
                agreed = selection
                pausedBy = nil
                invitation.merge(connection) { $1 }
                invitation["memberToken"] = "pmt_preview"
                return (201, invitation)
            }
            switch path {
            case "/v1/connection/pause": pausedBy = "person"
            case "/v1/connection/resume": pausedBy = nil
            case "/v1/connection/selection": selection = body["selection"] as? [String] ?? selection
            default: break
            }
            return (200, connection)
        }
    }

    private static var connection: [String: Any] {
        [
            "status": "active", "sending": pausedBy == nil, "pausedBy": pausedBy ?? NSNull(), "covered": true,
            "selection": selection, "agreed": agreed, "historyStart": yearAgo, "endsAt": NSNull(),
            "reminders": reminders,
            "server": [
                "url": "https://sync.example.test", "user": "5ea4d000-0000-4000-8000-000000000001", "token": "pcm_preview",
            ],
        ]
    }

    private static var yearAgo: Int { Int(Date().addingTimeInterval(-365 * 86_400).timeIntervalSince1970) * 1_000 }

    private static func item(_ key: String, _ name: String, _ detail: String, optional: Bool = false) -> [String: Any] {
        ["key": key, "name": name, "detail": detail, "optional": optional]
    }

    private static let reminders = ["afterDays": 3, "repeatDays": 7]

    private static var gymInvitation: [String: Any] {
        [
            "business": ["name": "Northside Strength", "verified": true, "logoUrl": NSNull(), "privacyUrl": "https://example.com/privacy"],
            "collection": [
                "id": "col_gym", "title": "Share your training with your coach",
                "items": [
                    item("HKWorkoutTypeIdentifier", "Workouts", "With heart rate and splits"),
                    item("routes", "Workout routes", "GPS maps", optional: true),
                    item("HKQuantityTypeIdentifierBodyMass", "Body Weight", "Each time you weigh in"),
                    item("daily:HKQuantityTypeIdentifierStepCount", "Steps", "One total a day"),
                ],
                "workouts": ["enhanced"], "cadence": "ongoing", "historyStart": yearAgo, "endsAt": NSNull(),
                "ethicsRef": NSNull(), "server": "sync.example.test", "reminders": reminders,
            ],
            "known": "name", "code": NSNull(), "covered": true, "consentText": NSNull(), "consentVersion": "v1",
        ]
    }

    /// The gym, asking for every type the way the website's Everything does.
    private static var everythingInvitation: [String: Any] {
        var invitation = gymInvitation
        guard var collection = invitation["collection"] as? [String: Any] else { return invitation }
        collection["items"] = HealthTypeCatalog.all.flatMap { type -> [[String: Any]] in
            if type.identifier == HealthTypeCatalog.workoutIdentifier {
                return [
                    item(type.identifier, type.displayName, "With heart rate and splits"),
                    item("routes", "Workout routes", "GPS maps", optional: true),
                ]
            }
            return type.kind == .quantity && type.estimatedSamplesPerDay > 100
                ? [item("daily:" + type.identifier, type.displayName, "One value a day")]
                : [item(type.identifier, type.displayName, "Each reading")]
        }
        collection["historyStart"] = NSNull()
        invitation["collection"] = collection
        return invitation
    }

    /// The gym, asking for twenty types.
    private static var mediumInvitation: [String: Any] {
        var invitation = gymInvitation
        guard var collection = invitation["collection"] as? [String: Any], var items = collection["items"] as? [[String: Any]] else {
            return invitation
        }
        let more = [
            "HKQuantityTypeIdentifierDistanceWalkingRunning", "HKQuantityTypeIdentifierActiveEnergyBurned",
            "HKQuantityTypeIdentifierAppleExerciseTime", "HKQuantityTypeIdentifierHeartRate", "HKQuantityTypeIdentifierRestingHeartRate",
            "HKQuantityTypeIdentifierHeartRateVariabilitySDNN", "HKQuantityTypeIdentifierVO2Max",
            "HKQuantityTypeIdentifierHeartRateRecoveryOneMinute", "HKQuantityTypeIdentifierBodyFatPercentage",
            "HKQuantityTypeIdentifierLeanBodyMass", "HKQuantityTypeIdentifierRespiratoryRate", "HKQuantityTypeIdentifierOxygenSaturation",
            "HKCategoryTypeIdentifierSleepAnalysis", "HKQuantityTypeIdentifierDietaryEnergyConsumed",
            "HKQuantityTypeIdentifierDietaryProtein", "HKQuantityTypeIdentifierDietaryWater",
        ]
        items += more.map { item($0, HealthTypeCatalog.descriptor(for: $0)?.displayName ?? $0, "Each reading") }
        collection["items"] = items
        invitation["collection"] = collection
        return invitation
    }

    private static var studyInvitation: [String: Any] {
        [
            "business": ["name": "Harbor Sleep Study", "verified": true, "logoUrl": NSNull(), "privacyUrl": "https://example.com/privacy"],
            "collection": [
                "id": "col_study", "title": "Share your sleep with this study",
                "items": [
                    item("HKCategoryTypeIdentifierSleepAnalysis", "Sleep", "Stages and time in bed"),
                    item("HKQuantityTypeIdentifierHeartRate", "Heart rate", "All day"),
                    item("HKQuantityTypeIdentifierHeartRateVariabilitySDNN", "Heart rate variability", "Each reading"),
                ],
                "workouts": [String](), "cadence": "ongoing", "historyStart": yearAgo,
                "endsAt": Int(Date().addingTimeInterval(190 * 86_400).timeIntervalSince1970) * 1_000,
                "ethicsRef": "HS-2026-114", "server": "sync.example.test",
            ],
            "known": "code", "code": "HS-4471", "covered": true,
            "consentText": """
                Why
                To learn how sleep changes with age and work hours.

                What you do
                Wear your watch to bed. Nothing else.

                Risks and benefits
                No physical risk. The results may not help you directly.

                Who can see it
                The study team, under your code.

                Leaving
                Leave in the app at any time. Ask us to delete what you already sent.
                """,
            "consentVersion": "v1",
        ]
    }

    // MARK: - URLProtocol

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        var body = request.httpBody ?? Data()
        // URLSession hands over a body as a stream.
        if let stream = request.httpBodyStream {
            stream.open()
            var bytes = [UInt8](repeating: 0, count: 65_536)
            while case let count = stream.read(&bytes, maxLength: bytes.count), count > 0 { body.append(contentsOf: bytes[..<count]) }
            stream.close()
        }
        let (status, value) = Self.answer(
            request.httpMethod ?? "GET", url.path, (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:])
        let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: (try? JSONSerialization.data(withJSONObject: value)) ?? Data())
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
#endif

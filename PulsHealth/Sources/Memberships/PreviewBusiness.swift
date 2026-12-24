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
    /// The rounds that were answered, and whether the request for more was.
    nonisolated(unsafe) private static var answered: [String: Int] = [:]
    nonisolated(unsafe) private static var hasRequest = true
    /// When the messages were sent is told from here. Told from now, a message
    /// that was read would be new again with every check-in.
    private static let started = Date()
    /// Moves with every change to the inbox.
    nonisolated(unsafe) private static var inboxAt = 1
    /// The answers its own server got.
    nonisolated(unsafe) private(set) static var surveyAnswers: [[String: Any]] = []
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

    /// A run this morning, for the question that waits for a workout.
    static let recentHealth: @Sendable ([MemberSurvey.When]) async -> RecentHealth? = { _ in
        // Of today, or nothing is asked about it.
        let end = max(Date().addingTimeInterval(-40 * 60), Calendar.current.startOfDay(for: Date()))
        var recent = RecentHealth()
        recent.workouts = [.init(id: UUID(uuidString: "5EA4D000-0000-4000-8000-000000000002")!, start: end.addingTimeInterval(-31 * 60), end: end, name: "running")]
        return recent
    }

    static var tokenCount: Int { lock.withLock { stores.values.filter { (try? $0.token()) != nil }.count } }

    static func reset() {
        lock.withLock {
            (selection, agreed, pausedBy, requests, stores) = ([], [], nil, [], [:])
            (answered, hasRequest, inboxAt, surveyAnswers) = ([:], true, 1, [])
        }
    }

    private static func answer(_ method: String, _ path: String, _ body: [String: Any]) -> (Int, [String: Any]) {
        lock.withLock {
            requests.append("\(method) \(path)")
            if path == "/v1/open" { return (200, ["open": listed]) }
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
            if parts.count == 5, parts[2] == "surveys", let round = body["round"] as? String {
                answered[round] = body["answeredAt"] as? Int ?? 0
                inboxAt += 1
            }
            switch path {
            case "/v1/connection/inbox": return (200, inbox)
            case "/v1/connection/request":
                let more = body["selection"] as? [String] ?? []
                (selection, agreed) = (selection + more, agreed + more)
                hasRequest = false
                inboxAt += 1
            case "/v1/surveys": // The business's own server.
                surveyAnswers.append(body)
                return (200, ["stored": true])
            case "/v1/connection/pause": pausedBy = "person"
            case "/v1/connection/resume": pausedBy = nil
            case "/v1/connection/selection": selection = body["selection"] as? [String] ?? selection
            default: break
            }
            return (200, connection)
        }
    }

    /// For the first screen of PulsHealth Share.
    private static var listed: [[String: Any]] { [
        [
            "business": ["name": "Northside Strength", "verified": true], "title": "Share your training with your coach",
            "detail": "Gym, workouts and weight", "code": "PREVIEWGYM",
        ],
        ["business": ["name": "Harbor Sleep Study", "verified": true], "title": "Sleep and heart rate", "detail": "Study of sleep"],
    ] }

    private static var connection: [String: Any] {
        [
            "status": "active", "sending": pausedBy == nil, "pausedBy": pausedBy ?? NSNull(), "covered": true,
            "selection": selection, "agreed": agreed, "historyStart": yearAgo, "endsAt": NSNull(),
            "reminders": reminders, "inboxAt": inboxAt,
            "server": [
                "url": "https://sync.example.test", "user": "5ea4d000-0000-4000-8000-000000000001", "token": "pcm_preview",
            ],
        ]
    }

    /// Only PulsHealth Share asks for it.
    private static var inbox: [String: Any] {
        let now = Date()
        func ago(_ hours: Double) -> Int { Int(started.addingTimeInterval(-hours * 3_600).timeIntervalSince1970) * 1_000 }
        func day(_ days: Double) -> String {
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.dateFormat = "yyyy-MM-dd"
            return format.string(from: now.addingTimeInterval(days * 86_400))
        }
        func round(_ days: Double) -> [String: Any] {
            [
                "round": day(days), "opens": day(days) + "T00:00", "due": day(days + 2),
                "answeredAt": answered[day(days)] ?? NSNull(),
            ]
        }
        return [
            "inboxAt": inboxAt,
            "messages": [
                [
                    "id": "m2", "sentAt": ago(1),
                    "text": "New plan from Monday: three short runs and one long one. Please weigh in before breakfast this week.",
                ],
                ["id": "m1", "sentAt": ago(75), "text": "Welcome! I can see your workouts now."],
            ],
            "request": hasRequest ? [
                "id": "r1", "note": "Your sleep helps me plan your rest days.",
                "items": [item("HKCategoryTypeIdentifierSleepAnalysis", "Sleep", "Stages and time in bed", optional: true)],
            ] as [String: Any] : NSNull(),
            "surveys": [[
                "id": "s1", "title": "Weekly reflection", "repeats": "Every week",
                "questions": [
                    [
                        "id": "q1", "kind": "scale", "text": "How hard did training feel this week?", "required": true,
                        "min": 1, "max": 10, "minLabel": "very easy", "maxLabel": "all I had",
                    ],
                    ["id": "q2", "kind": "text", "text": "Anything sore or painful?", "required": false],
                    [
                        "id": "q3", "kind": "number", "text": "What is your waist measurement?", "unit": "cm",
                        "help": "Around your belly button, breathing out.", "required": false,
                    ],
                    [
                        "id": "q4", "kind": "choice", "text": "How did you sleep?", "options": ["Well", "OK", "Badly"],
                        "multiple": false, "required": true,
                    ],
                ],
                "rounds": [round(0), round(7)], "remindedAt": NSNull(),
            ] as [String: Any], afterWorkout, painLog, energyLog],
        ]
    }

    private static var afterWorkout: [String: Any] {
        [
            "id": "s2", "title": "After a workout", "rounds": [Any](), "when": ["kind": "workout", "minutes": 10], "lockScreen": true,
            "questions": [
                [
                    "id": "q1", "kind": "choice", "text": "How did it feel?", "options": ["Easy", "Good", "Hard"],
                    "multiple": false, "required": true,
                ],
                ["id": "q2", "kind": "yesno", "text": "Did anything hurt?", "required": false],
                ["id": "q3", "kind": "text", "text": "Anything to add?", "required": false],
            ],
        ]
    }

    private static var painLog: [String: Any] {
        [
            "id": "s3", "title": "Pain or injury", "rounds": [Any](), "when": ["kind": "anytime"],
            "questions": [
                [
                    "id": "q1", "kind": "choice", "text": "Where does it hurt?", "options": ["Foot", "Knee", "Hip", "Back", "Shoulder"],
                    "multiple": true, "required": true,
                ],
                [
                    "id": "q2", "kind": "scale", "text": "How bad is it?", "required": true, "min": 1, "max": 10,
                    "minLabel": "hardly there", "maxLabel": "can’t train",
                ],
            ],
        ]
    }

    private static var energyLog: [String: Any] {
        [
            "id": "s4", "title": "Energy today", "rounds": [Any](), "when": ["kind": "anytime"],
            "questions": [[
                "id": "q1", "kind": "choice", "text": "How much energy do you have?", "options": ["Low", "Normal", "High"],
                "multiple": false, "required": true,
            ]],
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
                    item("routes", "Workout routes", "Maps, including near your home", optional: true),
                    item("HKQuantityTypeIdentifierBodyMass", "Body Weight", "Each time you weigh in"),
                    item("daily:HKQuantityTypeIdentifierStepCount", "Steps", "One total a day"),
                ],
                "workouts": ["enhanced"], "cadence": "ongoing", "historyStart": yearAgo, "endsAt": NSNull(),
                "ethicsRef": NSNull(), "server": "sync.example.test", "reminders": reminders,
            ],
            "known": "name", "asksName": true, "asksEmail": true, "code": NSNull(), "covered": true, "consentText": NSNull(), "consentVersion": "v1",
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
                    item("routes", "Workout routes", "GPS maps, including near home", optional: true),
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
        // A test leaves the app meanwhile, to see what is announced.
        if url.path == "/v1/connection/inbox" {
            Thread.sleep(forTimeInterval: UserDefaults.standard.double(forKey: "PulsPreviewInboxDelay"))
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

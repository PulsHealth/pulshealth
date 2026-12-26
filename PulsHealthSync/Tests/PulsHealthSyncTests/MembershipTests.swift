import Foundation
import Testing
@testable import PulsHealthSync

private let weight = "HKQuantityTypeIdentifierBodyMass"
private let steps = "HKQuantityTypeIdentifierStepCount"
private let dailySteps = "daily:HKQuantityTypeIdentifierStepCount"
private let workouts = HealthTypeCatalog.workoutIdentifier
private let user = "5ea4d000-0000-4000-8000-000000000001"
private let now = Date(timeIntervalSince1970: 1_797_900_000)

private func item(_ key: String, optional: Bool = false) -> MemberInvitation.Item {
    MemberInvitation.Item(key: key, name: key, detail: "Each one", optional: optional)
}

private func invitation(
    _ items: [MemberInvitation.Item], covered: Bool = true, cadence: String = "ongoing", known: String = "name",
    historyStart: Date? = nil, endsAt: Date? = nil
) -> MemberInvitation {
    MemberInvitation(
        business: .init(name: "Northside Strength", verified: true),
        collection: .init(
            id: "col_1", title: "Share your training with your coach", items: items, workouts: ["enhanced"],
            cadence: cadence, historyStart: historyStart, endsAt: endsAt, server: "sync.example.test"),
        known: known, covered: covered, consentVersion: "v1")
}

private func sample(_ type: String, at date: Date = now) -> SyncSample {
    SyncSample(uuid: UUID(), type: type, kind: .quantity, start: date, end: date, value: 1, unit: "kg")
}

private func batch(
    _ samples: [SyncSample] = [], aggregates: [AggregateSampleRow] = [], routes: [RoutePayload] = [],
    profile: ProfilePayload? = nil
) -> SyncBatch {
    SyncBatch(
        deviceID: "d", type: "mixed", reason: .incremental, samples: samples, deletions: [], routes: routes,
        aggregates: aggregates, profile: profile)
}

/// PulsHealth and a business's server, as far as one phone sees them. Holds
/// what they answer and records what they were asked.
private final class Business: @unchecked Sendable {
    let host = "\(UUID().uuidString.lowercased()).test"
    let sync = "\(UUID().uuidString.lowercased()).test"
    private let lock = NSLock()
    private var isReachable = true
    private var goodToken = "pcm_1"
    private var refusal: (status: Int, code: String, hasConnection: Bool)?
    private var pausedBy: String?
    private var isWaiting = false
    private var selection = [weight, dailySteps]
    private var calls: [(path: String, body: [String: Any], token: String?)] = []
    private var uploadCount = 0
    private var inbox: [String: Any] = [:]
    private var inboxAt: Int?
    private var more: [String] = []
    private var surveyStatus = 200
    /// Runs while PulsHealth answers a check-in, before the answer arrives.
    private var whileAnswering: (@Sendable () -> Void)?

    init() {
        MockURLProtocol.register(host: host) { [self] in answer($0) }
        MockURLProtocol.register(host: sync) { [self] in receive($0) }
    }

    func set(reachable: Bool) { lock.withLock { isReachable = reachable } }
    func whileAnswering(_ action: @escaping @Sendable () -> Void) { lock.withLock { whileAnswering = action } }
    func set(token: String) { lock.withLock { goodToken = token } }
    func approveEachPersonFirst() { lock.withLock { isWaiting = true } }
    func approve() { lock.withLock { isWaiting = false } }
    func pauseForEveryone() { lock.withLock { pausedBy = "business" } }
    func refuse(_ status: Int, _ code: String, connection: Bool = false) {
        lock.withLock { refusal = (status, code, connection) }
    }
    func send(_ next: [String: Any], at time: Int) {
        lock.withLock {
            inboxAt = time
            inbox = ["inboxAt": time, "messages": [Any](), "request": NSNull(), "surveys": [Any]()].merging(next) { $1 }
        }
    }
    func answerSurveys(with status: Int) { lock.withLock { surveyStatus = status } }
    func acceptAgain() { lock.withLock { refusal = nil } }
    var uploads: Int { lock.withLock { uploadCount } }
    var paths: [String] { lock.withLock { calls.map(\.path) } }
    func bodies(_ path: String) -> [[String: Any]] { lock.withLock { calls.filter { $0.path == path }.map(\.body) } }

    private func connection() -> [String: Any] {
        [
            "status": isWaiting ? "asked" : "active", "sending": pausedBy == nil && !isWaiting, "waiting": isWaiting,
            "pausedBy": pausedBy as Any? ?? NSNull(), "covered": !isWaiting,
            "selection": selection, "agreed": [weight, dailySteps] + more, "inboxAt": inboxAt as Any? ?? NSNull(), "historyStart": NSNull(), "endsAt": NSNull(),
            "server": ["url": "https://\(sync)", "user": user, "token": isWaiting ? "" : goodToken],
        ]
    }

    private func answer(_ request: MockURLProtocol.Recorded) -> MockURLProtocol.Reply {
        if request.request.url?.path == "/v1/connection" { lock.withLock { whileAnswering }?() }
        return lock.withLock {
            guard isReachable else { return .failure(.notConnectedToInternet) }
            let path = request.request.url!.path
            let body = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:]
            calls.append((path, body, request.request.value(forHTTPHeaderField: "Authorization")))
            func json(_ status: Int, _ value: [String: Any]) -> MockURLProtocol.Reply {
                .http(status, (try? JSONSerialization.data(withJSONObject: value)) ?? Data())
            }
            if let refusal {
                var value: [String: Any] = ["error": refusal.code, "message": "No."]
                if refusal.hasConnection { value["connection"] = connection() }
                return json(refusal.status, value)
            }
            switch path {
            case "/v1/open":
                return json(200, ["open": [
                    ["business": ["name": "Northside Strength", "verified": true], "title": "Training", "code": "7KQ2M4XY"],
                    ["business": ["name": "Harbor Sleep Study", "verified": true], "title": "Sleep", "detail": "Study"],
                ]])
            case "/v1/connection/pause": pausedBy = "person"
            case "/v1/connection/resume": pausedBy = nil
            case "/v1/connection/selection": selection = body["selection"] as? [String] ?? []
            case "/v1/connection/inbox": return json(200, inbox)
            case "/v1/connection/request":
                more = body["selection"] as? [String] ?? []
                selection += more
            default: break
            }
            var value = connection()
            if path.hasPrefix("/v1/join/") { value["memberToken"] = "pmt_1" }
            return json(200, value)
        }
    }

    private func receive(_ request: MockURLProtocol.Recorded) -> MockURLProtocol.Reply {
        lock.withLock {
            guard request.request.value(forHTTPHeaderField: "Authorization") == "Bearer \(goodToken)",
                  request.request.value(forHTTPHeaderField: "X-User-ID") == user else {
                return .http(401, Data(#"{"error":"unauthorized"}"#.utf8))
            }
            if request.request.url?.path == "/v1/surveys" {
                calls.append(("/v1/surveys", (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] ?? [:], nil))
                return .http(surveyStatus, Data(#"{"stored":true}"#.utf8))
            }
            uploadCount += 1
            return .http(200, Data(#"{"ok":true}"#.utf8))
        }
    }

    var client: MemberClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        return MemberClient(host: host, configuration: configuration)
    }
}

/// A phone that joined `business`.
private struct Phone {
    let sync: MemberSync
    let member = InMemoryTokenStore()
    let server = InMemoryTokenStore()
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)

    init(
        _ business: Business, _ invitation: MemberInvitation, knownAs: String = "Rosa Klein", email: String? = nil, joinedAt: Date? = nil, receivesInbox: Bool = false,
        recentHealth: @escaping @Sendable () -> RecentHealth? = { nil },
        facts: @escaping @Sendable () async -> Void = {}, onChange: @escaping @Sendable (MemberRecord) -> Void = { _ in }
    ) async throws {
        let application = MemberApplication(
            host: business.host, code: "7KQ2M4XY", review: MemberReview(invitation), knownAs: knownAs, email: email)
        var record = try await MemberSync.join(
            application, client: business.client, memberToken: member, serverToken: server, in: directory)
        if let joinedAt { record.joinedAt = joinedAt }
        sync = MemberSync(
            record: record, directory: directory, memberToken: member, serverToken: server, client: business.client,
            facts: {
                await facts()
                return .init(appVersion: "2.8", iosVersion: "27.0", backgroundRefresh: true)
            },
            accessPolicy: { .free }, receivesInbox: receivesInbox, hasReadings: { _, _ in nil },
            recentHealth: { _ in recentHealth() }, onChange: onChange)
    }
}

// MARK: - Links and invitations

@Suite struct MemberLinkTests {
    private func parse(_ text: String) throws -> MemberLink? {
        try MemberLink.parse(text) { $0 == "app.example.test" || $0.hasSuffix(".example.test:4000") }
    }

    @Test func readsBothWaysToWriteAnInvitation() throws {
        let invitation = MemberLink.join(host: "app.example.test", code: "7KQ2M4XY")
        #expect(try parse("https://app.example.test/join/7KQ2M4XY") == invitation)
        #expect(try parse(" https://App.Example.test/join/7kq2-m4xy/ ") == invitation)
        #expect(try parse("puls://join?code=7KQ2M4XY&host=app.example.test") == invitation)
        #expect(try parse("puls://fix?code=ABCD1234") == .fix)
        #expect(try parse("https://app.example.test/fix/ABCD1234") == .fix)
        #expect(try parse("pulsshare://join?code=7KQ2M4XY&host=app.example.test") == invitation)
        #expect(try parse("pulsshare://fix?code=ABCD1234") == .fix)
        #expect(MemberLink.typed("7kq2-m4xy", host: "app.example.test") == invitation)
        #expect(MemberLink.typed("7k", host: "app.example.test") == nil)
    }

    @Test func leavesOtherLinksToWhoeverReadsThem() throws {
        for text in [
            "", "puls://pair?url=x", "https://gym.test/join/7KQ2M4XY", "http://app.example.test/join/7KQ2M4XY",
            "https://app.example.test/", "https://gym.test/fix/ABCD1234", "https://app.example.test/join/7KQ2M4XY/more",
        ] {
            #expect(try parse(text) == nil, "\(text)")
        }
    }

    /// The name and "Verified" on the invitation are that host's word.
    @Test func turnsDownAnInvitationFromAnyoneElse() {
        for host in [
            "gym.test", "app.example.test.gym.test", "app.example.test@gym.test", "gym.test/.example.test:4000",
            "gym.test%23.example.test:4000",
        ] {
            #expect(throws: MemberLink.Failure.untrustedHost, "\(host)") {
                try parse("puls://join?code=7KQ2M4XY&host=\(host)")
            }
        }
        for text in ["puls://join?host=app.example.test", "puls://join?code=7KQ2M4XY", "https://app.example.test/join/1"] {
            #expect(throws: MemberLink.Failure.incomplete, "\(text)") { try parse(text) }
        }
    }
}

@Suite struct MemberReviewTests {
    @Test func onlyOptionalItemsHaveASwitch() {
        let routes = item("routes", optional: true)
        let training = item(workouts, optional: true)
        var review = MemberReview(invitation([training, routes, item(weight), item("HKNotAType", optional: true)]))
        #expect(review.isOn(training) == true)
        #expect(review.isOn(item(weight)) == nil)
        #expect(review.isOn(item("HKNotAType", optional: true)) == nil)
        #expect(review.selection == [workouts, "routes", weight])
        #expect(review.setup.includesRoutes)
        #expect(review.setup.includesEnhancedWorkouts)

        review.set(item(weight), on: false)
        #expect(review.selection.contains(weight), "What the invitation needs stays")
        // Routes belong to workouts and go with them.
        review.set(training, on: false)
        #expect(review.isOn(routes) == nil)
        #expect(review.selection == [weight])
        review.set(training, on: true)
        #expect(review.isOn(routes) == true)
    }

    @Test func aPlanWithAPlaceLiftsThePersonsOwnLimits() {
        let six = [weight, steps, workouts, "HKQuantityTypeIdentifierHeartRate", "HKQuantityTypeIdentifierHeight",
                   "HKQuantityTypeIdentifierBodyFatPercentage"].map { item($0) }
        let start = now.addingTimeInterval(-365 * 86_400)
        let covered = MemberReview(invitation(six, historyStart: start))
        #expect(covered.canContinue(.free))
        #expect(covered.start(.free, now: now) == start)
        #expect(!covered.isShortened(.free, now: now))

        let own = MemberReview(invitation(six, covered: false, historyStart: start))
        #expect(!own.canContinue(.free))
        #expect(own.typesOverLimit(.free) == 1)
        #expect(own.canContinue(.unrestricted))
        #expect(own.start(.free, now: now) == SyncAccessPolicy.free.earliestDate(now: now))
        #expect(own.isShortened(.free, now: now))
        #expect(!own.isShortened(.unrestricted, now: now))
    }

    /// Above Continue is one sentence; the rest is one tap away.
    @Test func theAgreementNamesTheBusinessAndTheDetailsWhatPulsHealthSees() {
        let gym = MemberReview(invitation([item(weight)]))
        #expect(gym.agreement == "By tapping Continue, you agree to share this with Northside Strength, "
            + "which is responsible for your data.")
        func details(_ review: MemberReview) -> String { review.privacyNotes.joined(separator: " ") }
        #expect(details(gym).contains("PulsHealth never receives your readings"))
        #expect(details(gym).contains("PulsHealth keeps your name or email"))
        #expect(details(gym).contains("You can leave at any time"))
        #expect(details(MemberReview(invitation([item(weight)], known: "code"))).contains("keeps your code"))
        #expect(!details(MemberReview(invitation([item(weight)], cadence: "once"))).contains("leave"))
    }

    @Test func aConsentFormKeepsItsWordsAndGetsItsHeadings() {
        var study = invitation([item(weight)])
        study.consentText = "Why\r\nTo learn how sleep changes.\n\nWho can see it?\nThe study team.\nNobody else\n\nThank you"
        let lines = study.consentLines
        #expect(lines.filter(\.isHeading).map(\.text) == ["Why", "Who can see it?"])
        #expect(lines.map(\.text).joined(separator: "\n") == study.consentText?.replacingOccurrences(of: "\r\n", with: "\n"))
    }
}

// MARK: - What leaves the phone

@Suite struct MemberRecordTests {
    private func record(_ selection: [String]) -> MemberRecord {
        let everything = invitation([item(weight), item(workouts), item("routes", optional: true), item(dailySteps)])
        return MemberRecord(
            MemberApplication(host: "h", code: "c", review: MemberReview(everything), knownAs: "Rosa"), joinedAt: now,
            connection: MemberConnection(
                status: "active", sending: true, covered: true, selection: selection, agreed: selection,
                server: .init(url: URL(string: "https://sync.example.test")!, user: user, token: "secret")))
    }

    private func day(_ start: Date) -> AggregateSampleRow {
        AggregateSampleRow(
            type: steps, function: .sum, intervalValue: 1, intervalUnit: .day, deviceFilter: .all,
            bucketStart: start, bucketEnd: start.addingTimeInterval(86_400), value: 10)
    }

    @Test func onlyWhatWasAgreedToGoesOut() {
        let route = RoutePayload(workoutUUID: UUID(), points: [])
        let all = batch(
            [sample(weight), sample("HKQuantityTypeIdentifierHeartRate")], aggregates: [day(now)], routes: [route],
            profile: ProfilePayload(name: "Rosa"))
        let some = record([weight]).trimmed(all)
        #expect(some.samples.map(\.type) == [weight])
        #expect(some.aggregates.isEmpty)
        #expect(some.routes.isEmpty)
        #expect(some.profile == nil)
        #expect(record([workouts]).trimmed(all).routes.isEmpty)
        #expect(record([workouts, "routes", dailySteps]).trimmed(all).routes.count == 1)
        #expect(record([dailySteps]).trimmed(all).aggregates.count == 1)
    }

    /// "The highest of each hour" is not "one value a day" of the same type.
    @Test func anAggregateIsAgreedToAsAWhole() {
        let heart = "HKQuantityTypeIdentifierHeartRate", hourly = "aggregate:\(heart):max:hour"
        func row(_ function: AggregateFunction, _ unit: AggregateIntervalUnit, _ hour: Int = 0) -> AggregateSampleRow {
            let start = now.addingTimeInterval(Double(hour) * 3_600)
            return AggregateSampleRow(
                type: heart, function: function, intervalValue: 1, intervalUnit: unit, deviceFilter: .all,
                bucketStart: start, bucketEnd: start.addingTimeInterval(3_600), value: 90, unit: "count/min")
        }
        var record = record([hourly])
        #expect(record.selection.aggregates.map(\.text) == ["\(heart):max:hour"])
        #expect(record.selection.dailyTypes.isEmpty)
        let sent = record.trimmed(batch(
            aggregates: [row(.max, .hour), row(.max, .hour, 1), row(.max, .day), row(.average, .hour), row(.average, .day)]))
        #expect(sent.aggregates == [row(.max, .hour), row(.max, .hour, 1)])

        record.count(sent, bytes: 60)
        #expect(record.counts == [hourly: MemberRecord.Count(records: 2, bytes: 60)])
        record.counts = [:]
        record.count(sent, bytes: 60)
        #expect(record.counts.isEmpty, "The same hours again")

        // Both of one type, each under its own key.
        let daily = "daily:\(heart)"
        let usual = AggregateConfig.dailyDefault(for: heart)!
        var both = self.record([hourly, daily])
        both.count(both.trimmed(batch(aggregates: [row(.max, .hour), row(usual.function, .day)])), bytes: 20)
        #expect(both.counts.mapValues(\.records) == [hourly: 1, daily: 1])
    }

    @Test func anItemForAnAggregateKnowsItsTypeAndWhatThisIPhoneCanDo() {
        let heart = "HKQuantityTypeIdentifierHeartRate"
        #expect(item("aggregate:\(heart):max:hour").type == heart)
        #expect(item("aggregate:\(heart):max:hour:watch").isAvailable)
        for text in ["\(heart):median:hour", "\(heart):sum:hour", "\(heart):max:minute", "\(heart):max", "NoSuchType:max:hour"] {
            #expect(!item("aggregate:\(text)").isAvailable, "\(text)")
        }
        #expect(item(dailySteps).type == steps)
        #expect(item(dailySteps).isAvailable)
        #expect(!item("daily:HKCategoryTypeIdentifierSleepAnalysis").isAvailable)
    }

    @Test func aPauseThatWasLeftOutStaysOut() {
        var record = record([weight, dailySteps])
        record.skipped = [DateInterval(start: now, duration: 86_400)]
        let hour: TimeInterval = 3_600
        let sent = record.trimmed(batch(
            [sample(weight, at: now.addingTimeInterval(-hour)), sample(weight, at: now.addingTimeInterval(hour)),
             sample(weight, at: now.addingTimeInterval(86_400))],
            // A day with part of the pause in it, and the day after.
            aggregates: [day(now.addingTimeInterval(-hour)), day(now.addingTimeInterval(86_400))]))
        #expect(sent.samples.count == 2)
        #expect(sent.aggregates.map(\.bucketStart) == [now.addingTimeInterval(86_400)])
    }

    @Test func aDayAndARouteCountOnce() {
        var record = record([workouts, "routes", dailySteps])
        let days = (0..<5).map { day(now.addingTimeInterval(Double($0) * 86_400)) }
        func route(_ workout: UUID, _ minutes: Range<Int>) -> RoutePayload {
            RoutePayload(workoutUUID: workout, points: minutes.map {
                RoutePoint(t: now.addingTimeInterval(Double($0) * 60), lat: 1, lon: 2)
            })
        }
        let (run, ride) = (UUID(), UUID())
        // A day without a reading is not one, and a long route comes in parts.
        var none = day(now.addingTimeInterval(5 * 86_400))
        none.value = nil
        record.count(batch(aggregates: days + [none], routes: [route(run, 0..<30)]), bytes: 700)
        record.count(batch(routes: [route(run, 30..<60)]), bytes: 100)
        #expect(record.counts[dailySteps]?.records == 5)
        #expect(record.counts["routes"]?.records == 1)

        // The last week again, with the day that has a reading now.
        record.counts = [:]
        let later = now.addingTimeInterval(9_000)
        none.value = 10
        record.count(batch(aggregates: days + [none], routes: [route(run, 0..<60), route(ride, 90..<99)]), bytes: 80, at: later)
        #expect(record.counts[dailySteps] == MemberRecord.Count(records: 1, bytes: 10))
        #expect(record.counts["routes"] == MemberRecord.Count(records: 1, bytes: 10))
        record.counts = [:]
        record.count(batch(aggregates: days, routes: [route(run, 0..<30), route(run, 30..<60)]), bytes: 70, at: later)
        #expect(record.counts.isEmpty)
        #expect(record.sent[dailySteps] == later)
    }

    /// A pass for recent workouts sends the newest first.
    @Test func routesCountOnceInEitherOrder() {
        var record = record([workouts, "routes"])
        func route(_ workout: UUID, _ hour: Int) -> RoutePayload {
            RoutePayload(workoutUUID: workout, points: [
                RoutePoint(t: now.addingTimeInterval(Double(hour) * 3_600), lat: 1, lon: 2),
                RoutePoint(t: now.addingTimeInterval(Double(hour) * 3_600 + 600), lat: 1, lon: 2),
            ])
        }
        let (morning, evening) = (UUID(), UUID())
        record.count(batch(routes: [route(evening, 10)]), bytes: 10)
        record.count(batch(routes: [route(morning, 1)]), bytes: 10)
        #expect(record.counts["routes"]?.records == 2)
        record.count(batch(routes: [route(morning, 1), route(evening, 10)]), bytes: 10)
        #expect(record.counts["routes"]?.records == 2)

        // More than are remembered: the oldest are over, not new again.
        let more = (0..<MemberRecord.routesKept).map { route(UUID(), 20 + $0) }
        record.count(batch(routes: more), bytes: 10)
        record.count(batch(routes: [route(morning, 1), route(evening, 10)] + more), bytes: 10)
        #expect(record.counts["routes"]?.records == 2 + more.count)

        // Counted by an earlier build, which kept only up to when.
        var older = self.record([workouts, "routes"])
        older.countedThrough = ["routes": now.addingTimeInterval(5 * 3_600)]
        older.count(batch(routes: [route(morning, 1), route(evening, 10)]), bytes: 10)
        #expect(older.counts["routes"]?.records == 1)
    }

    @Test func aDayAfterTheEndNothingGoesOut() {
        var record = record([weight])
        record.connection.endsAt = now
        #expect(record.isSending(at: now.addingTimeInterval(3_600)))
        #expect(!record.isSending(at: now.addingTimeInterval(90_000)))
    }

    @Test func theTokenIsNeverInTheRecord() throws {
        let text = String(decoding: try JSONEncoder.puls.encode(record([weight])), as: UTF8.self)
        #expect(!text.contains("secret"))
    }
}

@Suite struct MemberSyncTests {
    // One copy: an ongoing one would register observers with HealthKit.
    private let asked = invitation([item(weight), item(dailySteps, optional: true)], cadence: "once")

    @Test func joiningTwiceIsOnePersonWithTheLastChoice() async throws {
        let business = Business()
        var review = MemberReview(asked)
        var application = MemberApplication(host: business.host, code: "7KQ2M4XY", review: review, knownAs: "Rosa Klein")
        business.set(reachable: false)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let (member, server) = (InMemoryTokenStore(), InMemoryTokenStore())
        await #expect(throws: MemberClient.Failure.unreachable) {
            try await MemberSync.join(
                application, client: business.client, memberToken: member, serverToken: server, in: folder)
        }
        #expect(try MemberSync.load(from: folder) == nil)

        // The server kept both items from a try whose answer was lost.
        business.set(reachable: true)
        review.set(item(dailySteps, optional: true), on: false)
        application.selection = review.selection
        let record = try await MemberSync.join(
            application, client: business.client, memberToken: member, serverToken: server, in: folder)
        #expect(record.connection.selection == [weight])
        #expect(business.paths == ["/v1/join/7KQ2M4XY", "/v1/connection/selection"])
        let sent = business.bodies("/v1/join/7KQ2M4XY")[0]
        #expect(sent["installId"] as? String == application.id.uuidString)
        #expect(sent["name"] as? String == "Rosa Klein")
        #expect(sent["code"] == nil)
        #expect(sent["adult"] as? Bool == true)
        #expect(try member.token() == "pmt_1")
        #expect(try server.token() == "pcm_1")
        // Dates are written to the millisecond.
        var saved = try #require(try MemberSync.load(from: folder))
        saved.joinedAt = record.joinedAt
        #expect(saved == record)
    }

    /// One server can hold the person's own data and a collection's, and keeps an
    /// ID once.
    @Test func everyMemberHasIDsOfTheirOwn() {
        let reading = sample(weight), workout = UUID()
        var original = batch(
            [reading],
            routes: [RoutePayload(workoutUUID: workout, points: [])])
        original.deletions = [SyncDeletion(uuid: reading.uuid, type: weight)]
        original.series = [WorkoutSeriesPayload(workoutUUID: workout, type: "heartRate", points: [])]
        let user = UUID().uuidString
        let sent = original.withIDs(for: user)

        #expect(sent.samples[0].uuid != reading.uuid)
        #expect(sent.deletions[0].uuid == sent.samples[0].uuid, "a deletion finds what was sent")
        #expect(sent.routes[0].workoutUUID != workout)
        #expect(sent.series[0].workoutUUID == sent.routes[0].workoutUUID)
        #expect(sent.batchID == original.batchID)
        #expect(original.withIDs(for: user.lowercased()).samples == sent.samples, "sent again, it is the same reading")
        #expect(original.withIDs(for: UUID().uuidString).samples[0].uuid != sent.samples[0].uuid)

        let fixed = batch([SyncSample(
            uuid: UUID(uuidString: "00000000-0000-4000-8000-000000000001")!, type: weight, kind: .quantity,
            start: now, end: now, value: 1, unit: "kg")])
        #expect(fixed.withIDs(for: "5ea4d000-0000-4000-8000-000000000001").samples[0].uuid.uuidString
            == "903EC3F2-E467-82C2-B401-57B249F8692C")
    }

    @Test func aCheckInCountsWhatTheServerConfirmed() async throws {
        let business = Business()
        let phone = try await Phone(business, asked)
        _ = try await phone.sync.upload(batch([sample(weight), sample(weight), sample(steps)]))
        #expect(business.uploads == 1)
        let first = try #require(business.bodies("/v1/connection").first)
        let types = try #require(first["types"] as? [[String: Any]])
        #expect(types.count == 1)
        #expect(types[0]["type"] as? String == weight)
        #expect(types[0]["records"] as? Int == 2)
        #expect(first["finished"] as? Bool == false)

        // Unanswered, a check-in goes again as it was, before the next one.
        business.set(reachable: false)
        await #expect(throws: Never.self) { _ = try await phone.sync.upload(batch([sample(weight)])) }
        await phone.sync.checkIn()
        business.set(reachable: true)
        await phone.sync.checkIn()
        let later = business.bodies("/v1/connection").dropFirst()
        #expect(later.map { ($0["types"] as? [[String: Any]])?.first?["records"] as? Int } == [1, nil])
        #expect(await phone.sync.record.counts.isEmpty)
        #expect(await phone.sync.record.outbox == nil)
    }

    @Test func theListAsksWithoutSayingWhoAsks() async throws {
        let business = Business()
        let listed = try await business.client.openInvitations()
        #expect(listed.map(\.business.name) == ["Northside Strength", "Harbor Sleep Study"])
        #expect(listed[0].link(host: business.host) == .join(host: business.host, code: "7KQ2M4XY"))
        #expect(listed[1].link(host: business.host) == nil, "Needs a code")
        #expect(business.paths == ["/v1/open"])
        business.refuse(404, "not_found")
        #expect(try await business.client.openInvitations().isEmpty, "A server without a list")
    }

    /// The business chose what it knows people by, and only that is sent.
    @Test(arguments: [
        (nil, nil, "your name or email", ["name": "Rosa Klein"]),
        (true, false, "your name", ["name": "Rosa Klein"]),
        (true, true, "your name and email", ["name": "Rosa Klein", "email": "rosa@example.com"]),
        (false, true, "your email", ["email": "rosa@example.com"]),
    ] as [(Bool?, Bool?, String, [String: String])])
    func onlyWhatWasAskedIsSaid(name: Bool?, email: Bool?, sentence: String, sent: [String: String]) async throws {
        var invitation = asked
        invitation.asksName = name
        invitation.asksEmail = email
        #expect(MemberReview(invitation).privacyNotes.contains { $0.contains("PulsHealth keeps \(sentence), an ID") })
        let business = Business()
        let address = "rosa@example.com"
        let phone = try await Phone(
            business, invitation, knownAs: invitation.asksForName ? "Rosa Klein" : address, email: address)
        let body = try #require(business.bodies("/v1/join/7KQ2M4XY").first)
        #expect(body.filter { ["name", "email", "code"].contains($0.key) } as? [String: String] == sent)
        #expect(await phone.sync.record.email == (email == true ? address : nil))
    }

    @Test func nothingGoesOutBeforeTheBusinessApproves() async throws {
        let business = Business()
        business.approveEachPersonFirst()
        let phone = try await Phone(business, asked)
        #expect(try phone.server.token() == nil)
        #expect(await phone.sync.record.isWaiting)
        #expect(await !phone.sync.record.isSending())
        await phone.sync.checkIn()
        #expect(await phone.sync.record.isWaiting)
        #expect(business.uploads == 0)

        business.approve()
        await phone.sync.checkIn()
        #expect(await phone.sync.record.isSending())
        #expect(await phone.sync.record.isCovered)
        #expect(try phone.server.token() == "pcm_1")
        _ = try await phone.sync.upload(batch([sample(weight)]))
        #expect(business.uploads == 1)
        #expect(await phone.sync.record.skipped.isEmpty, "Waiting is no pause: nothing of that time is left out")
    }

    @Test func nothingOutsideTheSelectionIsUploaded() async throws {
        let business = Business()
        let phone = try await Phone(business, asked)
        _ = try await phone.sync.upload(batch([sample("HKQuantityTypeIdentifierHeartRate")]))
        #expect(business.uploads == 0)
    }

    @Test func aReplacedKeyIsPickedUpOnTheWay() async throws {
        let business = Business()
        let phone = try await Phone(business, asked)
        business.set(token: "pcm_2")
        _ = try await phone.sync.upload(batch([sample(weight)]))
        #expect(business.uploads == 1)
        #expect(try phone.server.token() == "pcm_2")
        #expect(await phone.sync.record.serverError == nil)
        #expect(business.bodies("/v1/connection").first?["serverError"] as? String == "unauthorized")
    }

    @Test func aPauseCountsAtOnceAndIsToldLater() async throws {
        let business = Business()
        let phone = try await Phone(business, asked)
        business.set(reachable: false)
        await phone.sync.pause()
        #expect(await phone.sync.record.isPausedByPerson)
        await #expect(throws: CancellationError.self) { try await phone.sync.upload(batch([sample(weight)])) }
        #expect(business.uploads == 0)

        business.set(reachable: true)
        await phone.sync.checkIn()
        #expect(business.paths.contains("/v1/connection/pause"))
        #expect(await phone.sync.record.change == nil)
        // It survives a restart.
        #expect(try MemberSync.load(from: phone.directory)?.isPausedByPerson == true)

        try await phone.sync.resume(skipping: true)
        #expect(await !phone.sync.record.isPausedByPerson)
        #expect(await phone.sync.record.skipped.count == 1)
        #expect(business.paths.last == "/v1/connection/resume")
    }

    @Test func aClosedConnectionStopsAndForgetsItsTokens() async throws {
        let business = Business()
        let phone = try await Phone(business, asked)
        business.refuse(410, "closed")
        await phone.sync.checkIn()
        #expect(await phone.sync.record.phase == .ended)
        #expect(try phone.member.token() == nil)
        #expect(try phone.server.token() == nil)
        await #expect(throws: CancellationError.self) { try await phone.sync.upload(batch([sample(weight)])) }
    }

    @Test func aRemovalIsHeardBeforeTheNextReadingGoes() async throws {
        let business = Business()
        let phone = try await Phone(business, asked, joinedAt: now.addingTimeInterval(-86_400))
        _ = try await phone.sync.upload(batch([sample(weight)]))
        #expect(business.uploads == 1)
        // Asked again only after a while.
        _ = try await phone.sync.upload(batch([sample(weight)]))
        #expect(business.bodies("/v1/connection").count { $0.isEmpty } == 1)

        let removed = Business()
        let other = try await Phone(removed, asked, joinedAt: now.addingTimeInterval(-86_400))
        removed.refuse(410, "closed")
        await #expect(throws: CancellationError.self) { try await other.sync.upload(batch([sample(weight)])) }
        #expect(removed.uploads == 0)
        #expect(await other.sync.record.phase == .ended)
    }

    @Test func pulsHealthBeingAwayHoldsNothingUp() async throws {
        let business = Business()
        let phone = try await Phone(business, asked, joinedAt: now.addingTimeInterval(-86_400))
        business.set(reachable: false)
        _ = try await phone.sync.upload(batch([sample(weight)]))
        #expect(business.uploads == 1)
    }

    @Test func whenThePlanEndsItGoesOnWithinThePersonsOwnLimits() async throws {
        let business = Business()
        let phone = try await Phone(business, asked)
        #expect(await phone.sync.record.isCovered)
        business.set(token: "pcm_2")
        business.refuse(410, "ended", connection: true)
        await phone.sync.checkIn()
        #expect(await phone.sync.record.phase == .planEnded)
        #expect(await !phone.sync.record.isCovered)
        #expect(try phone.server.token() == "pcm_2")
        _ = try await phone.sync.upload(batch([sample(weight)]))
        #expect(business.uploads == 1)
    }

    @Test func leavingStopsAtOnceAndIsToldLater() async throws {
        let business = Business()
        let phone = try await Phone(business, asked)
        business.set(reachable: false)
        #expect(await !phone.sync.leave())
        #expect(try phone.server.token() == nil)
        await #expect(throws: CancellationError.self) { try await phone.sync.upload(batch([sample(weight)])) }
        business.set(reachable: true)
        #expect(await phone.sync.finishLeaving())
        #expect(business.paths.last == "/v1/connection/leave")
        #expect(try phone.member.token() == nil)
    }

    /// Collects the phone for closures that are made before it.
    private final class Later: @unchecked Sendable { var phone: Phone? }

    @Test func leavingStopsACheckInThatIsBeingWritten() async throws {
        let business = Business()
        let later = Later()
        let phone = try await Phone(business, asked, facts: { _ = await later.phone?.sync.leave() })
        later.phone = phone
        await phone.sync.checkIn()
        #expect(business.paths.last == "/v1/connection/leave")
        #expect(!business.paths.contains("/v1/connection"))
    }

    enum Answer: CaseIterable { case usual, planEnds, planIsBack, lastOfOneCopy }

    /// One at a time: each holds a thread until the person has left.
    @Test(.serialized, arguments: Answer.allCases) func anAnswerAfterLeavingChangesNothing(_ answer: Answer) async throws {
        let business = Business()
        let left = DispatchSemaphore(value: 0)
        let phone = try await Phone(business, asked, onChange: { if $0.phase == .left { left.signal() } })
        if answer == .planIsBack {
            business.refuse(410, "ended", connection: true)
            await phone.sync.checkIn()
            #expect(await phone.sync.record.phase == .planEnded)
            business.acceptAgain()
        }
        business.whileAnswering {
            Task { await phone.sync.leave() }
            #expect(left.wait(timeout: .now() + 10) == .success)
        }
        if answer == .planEnds { business.refuse(410, "ended", connection: true) }
        await phone.sync.checkIn(finished: answer == .lastOfOneCopy)
        #expect(await phone.sync.record.phase == .left)
        #expect(try phone.server.token() == nil)
        // PulsHealth hears of it, then or later.
        #expect(await phone.sync.finishLeaving())
        #expect(business.paths.contains("/v1/connection/leave"))
    }

    @Test func anItemTurnedOffStopsBeforeAnyoneAnswers() async throws {
        let business = Business()
        let phone = try await Phone(business, asked)
        business.set(reachable: false)
        try await phone.sync.set(dailySteps, shared: false)
        #expect(await phone.sync.record.connection.selection == [weight])
        #expect(await phone.sync.record.isOn(item(dailySteps, optional: true)) == false)
        #expect(await phone.sync.record.isOn(item(weight)) == nil)

        business.set(reachable: true)
        await phone.sync.checkIn()
        #expect(business.bodies("/v1/connection/selection").first?["selection"] as? [String] == [weight])
        #expect(await phone.sync.record.connection.selection == [weight])

        try await phone.sync.set(dailySteps, shared: true)
        #expect(await phone.sync.record.connection.selection == [weight, dailySteps])
        // Not one of the things this person agreed to.
        try await phone.sync.set(workouts, shared: true)
        #expect(await phone.sync.record.connection.selection == [weight, dailySteps])
    }
}

// MARK: - Reminders

@Suite struct MemberInboxTests {
    // Not one copy: that would end with its check-in. Nothing here starts an engine.
    private let asked = invitation([item(weight), item(dailySteps, optional: true)])
    private let sleep = "HKCategoryTypeIdentifierSleepAnalysis"

    private func survey(_ rounds: [[String: Any]], kind: String = "scale") -> [String: Any] {
        [
            "id": "s1", "title": "Weekly reflection", "remindedAt": NSNull(), "rounds": rounds,
            "questions": [["id": "q1", "kind": kind, "text": "How hard?", "required": true, "min": 1, "max": 10]],
        ]
    }

    private func round(_ name: String, _ opens: String, _ due: String, answeredAt: Any = NSNull()) -> [String: Any] {
        ["round": name, "opens": opens, "due": due, "answeredAt": answeredAt]
    }

    private func phone(_ business: Business) async throws -> Phone {
        try await Phone(business, asked, joinedAt: Date(timeIntervalSinceNow: -7_200), receivesInbox: true)
    }

    @Test func messagesArriveOnceTheInboxChanged() async throws {
        let business = Business()
        let phone = try await phone(business)
        await phone.sync.checkIn()
        #expect(!business.paths.contains("/v1/connection/inbox"))

        business.send(["messages": [["id": "m1", "text": "Hello", "sentAt": 1_797_900_000_000]]], at: 1)
        await phone.sync.checkIn()
        await phone.sync.checkIn()
        #expect(business.paths.filter { $0 == "/v1/connection/inbox" }.count == 1)
        #expect(await phone.sync.record.unreadMessages.map(\.text) == ["Hello"])
        await phone.sync.markMessagesRead()
        let saved = try #require(try MemberSync.load(from: phone.directory))
        #expect(saved.unreadMessages.isEmpty)
        #expect(saved.messages.count == 1)
    }

    /// The first readings can take minutes, and a survey may be due today.
    @Test func whoeverJustJoinedGetsTheInboxBeforeAnythingElse() async throws {
        let business = Business()
        business.send(["messages": [["id": "m1", "text": "Welcome", "sentAt": 1_797_900_000_000]]], at: 1)
        business.pauseForEveryone() // Or the engine would start, and ask HealthKit.
        let phone = try await Phone(business, asked, receivesInbox: true)
        await phone.sync.sync()
        #expect(business.paths.dropFirst().first == "/v1/connection/inbox", "\(business.paths)")
        #expect(business.paths.filter { $0 == "/v1/connection/inbox" }.count == 1)
        #expect(await phone.sync.record.messages.map(\.text) == ["Welcome"])
    }

    @Test func anAppWithoutAnInboxLeavesItOnTheServer() async throws {
        let business = Business()
        let phone = try await Phone(business, asked)
        business.send([:], at: 1)
        await phone.sync.checkIn()
        #expect(!business.paths.contains("/v1/connection/inbox"))
    }

    @Test func answersGoToTheBusinessAndPulsHealthOnlyHearsOfThem() async throws {
        let business = Business()
        let phone = try await phone(business)
        business.send(["surveys": [survey([round("r1", "2020-01-01T00:00", "2100-01-01")])]], at: 1)
        await phone.sync.checkIn()
        let open = try #require(await phone.sync.record.openRounds().first)
        let answers = SurveyAnswers(
            open, person: "Rosa Klein", answers: [.init(open.survey.questions[0], .number(7))],
            answeredAt: Date(timeIntervalSince1970: 1_798_055_973.593_638))

        // A server that is too old for surveys: they wait, and count as answered.
        business.answerSurveys(with: 404)
        await phone.sync.send(answers)
        #expect(await phone.sync.record.hasUnsentAnswers)
        #expect(await phone.sync.record.openRounds().isEmpty)
        #expect(!business.paths.contains("/v1/connection/surveys/s1/done"))

        business.answerSurveys(with: 200)
        await phone.sync.send(answers)
        let sent = try #require(business.bodies("/v1/surveys").last)
        #expect(sent["person"] as? String == "Rosa Klein")
        #expect(sent["round"] as? String == "r1")
        #expect((sent["answers"] as? [[String: Any]])?.first?["value"] as? Int == 7)
        let note = try #require(business.bodies("/v1/connection/surveys/s1/done").first)
        #expect(Set(note.keys) == ["round", "answeredAt"], "never an answer")
        // The server refuses a part of a millisecond, and with it the answers.
        #expect(sent["answeredAt"] as? Double == 1_798_055_973_593)
        #expect(note["answeredAt"] as? Double == 1_798_055_973_593)
        let record = await phone.sync.record
        #expect(record.outgoing?.isEmpty == true, "the answers are not kept")
        #expect(record.doneRounds.map(\.round) == ["r1"])
        #expect(record.openRounds().isEmpty)
    }

    @Test func aMessageArrivesWhileTheAppIsOpen() async throws {
        let business = Business()
        let phone = try await phone(business)
        business.send(["messages": [["id": "m1", "text": "Welcome!", "sentAt": 1_797_600_000_000]]], at: 1)
        await phone.sync.lookForNews()
        #expect(await phone.sync.record.messages.map(\.text) == ["Welcome!"])
        let asked = business.paths.count
        await phone.sync.lookForNews()
        #expect(business.paths.count == asked, "not again at once")
    }

    @Test func aYesToARequestAddsTheItem() async throws {
        let business = Business()
        let phone = try await phone(business)
        let wanted: [String: Any] = ["key": sleep, "name": "Sleep", "detail": "Each night", "optional": true]
        business.send(["request": ["id": "r1", "note": "Please", "items": [wanted]]], at: 1)
        await phone.sync.pause() // Or the engine would start, and ask HealthKit.
        await phone.sync.checkIn()
        let request = try #require(await phone.sync.record.openRequest)
        try await phone.sync.answer(request, selection: [sleep])
        let sent = try #require(business.bodies("/v1/connection/request").first)
        #expect(sent["accept"] as? Bool == true)
        #expect(sent["selection"] as? [String] == [sleep])
        let record = await phone.sync.record
        #expect(record.openRequest == nil)
        #expect(record.selection.rawTypes == [weight, sleep])
        let added = try #require(record.invitation.collection.items.last)
        #expect(added.key == sleep)
        #expect(record.isOn(added) == true)
    }

    @Test func workoutsAskedForLaterKeepTheirDetails() async throws {
        let business = Business()
        let phone = try await phone(business)
        let key = HealthTypeCatalog.workoutIdentifier
        let wanted: [String: Any] = ["key": key, "name": "Workouts", "detail": "With heart rate", "optional": true]
        business.send(["request": ["id": "r1", "note": NSNull(), "items": [wanted], "workouts": ["enhanced"]]], at: 1)
        await phone.sync.pause()
        await phone.sync.checkIn()
        #expect(await phone.sync.record.setup(adding: [key]).includesEnhancedWorkouts)
        let request = try #require(await phone.sync.record.openRequest)
        try await phone.sync.answer(request, selection: [key])
        #expect(await phone.sync.record.selection.includesEnhancedWorkouts)
    }

    @Test func roundsOpenAtThePhonesOwnTime() async throws {
        let business = Business()
        let phone = try await phone(business)
        business.send(["surveys": [survey([
            round("w1", "2026-12-18T17:00", "2026-12-20", answeredAt: 1_797_600_000_000),
            round("w2", "2026-12-25T17:00", "2027-01-02"),
            round("w3", "2027-01-01T17:00", "2027-01-03"),
        ])]], at: 1)
        await phone.sync.checkIn()
        let record = await phone.sync.record
        let rome = try #require(TimeZone(identifier: "Europe/Rome"))
        func at(_ text: String) throws -> Date { try #require(ISO8601DateFormatter().date(from: text)) }
        func open(_ text: String) throws -> [String] { record.openRounds(at: try at(text), timeZone: rome).map(\.name) }

        #expect(try open("2026-12-19T12:00:00Z") == [], "answered")
        #expect(try open("2026-12-25T15:59:00Z") == [])
        #expect(try open("2026-12-25T16:00:00Z") == ["w2"], "5 PM in Rome")
        #expect(try open("2027-01-01T16:00:00Z") == ["w3"], "only the newest")
        #expect(try open("2027-01-03T22:59:00Z") == ["w3"], "until the end of its last day")
        #expect(try open("2027-01-03T23:00:00Z") == [])
        #expect(record.comingRounds(after: try at("2026-12-20T00:00:00Z"), timeZone: rome).map(\.name) == ["w2", "w3"])
        #expect(record.doneRounds.map(\.round) == ["w1"])
    }

    // MARK: Questions after something happened

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Rome")!
        return calendar
    }()

    private func at(_ text: String) throws -> Date { try #require(ISO8601DateFormatter().date(from: text)) }

    private func waiting(_ id: String, _ when: [String: Any]) -> [String: Any] {
        survey([], kind: "yesno").merging(["id": id, "when": when, "lockScreen": true]) { $1 }
    }

    /// Someone who shares weight, workouts and sleep, with these surveys.
    private func record(_ surveys: [[String: Any]], items: [MemberInvitation.Item]? = nil) async throws -> MemberRecord {
        let business = Business()
        let invited = invitation(items ?? [item(weight), item(workouts), item(sleep)])
        let phone = try await Phone(business, invited, joinedAt: try at("2026-12-01T08:00:00Z"), receivesInbox: true)
        business.send(["surveys": surveys], at: 1)
        await phone.sync.checkIn()
        var record = await phone.sync.record
        record.connection.selection = invited.collection.items.map(\.key)
        record.connection.agreed = record.connection.selection
        return record
    }

    @Test func aWorkoutIsAskedAboutOnceUntilTheNextDayEnds() async throws {
        var record = try await record([
            waiting("s1", ["kind": "workout"]), waiting("s2", ["kind": "workout", "activities": ["yoga"], "minutes": 20]),
        ])
        let end = try at("2026-12-18T07:00:00Z")
        let run = RecentHealth.Reading(start: end.addingTimeInterval(-1_800), end: end, name: "running")
        let yoga = RecentHealth.Reading(start: end.addingTimeInterval(-9_000), end: end.addingTimeInterval(-8_400), name: "yoga")
        var recent = RecentHealth()
        recent.workouts = [run, yoga]
        let now = end.addingTimeInterval(60)
        record.notice(recent, at: now, calendar: calendar)
        let open = record.openRounds(at: now)
        #expect(open.map(\.survey.id) == ["s1"], "ten minutes of yoga are not twenty")
        let round = try #require(open.first)
        #expect(round.about?.name == "running")
        #expect(round.about?.id == UUID(for: user, run.id), "the ID its server knows")
        #expect(round.name == "event-\(UUID(for: user, run.id).uuidString)")
        #expect(record.openRounds(at: try at("2026-12-19T22:59:00Z")).count == 1)
        #expect(record.openRounds(at: try at("2026-12-19T23:00:00Z")).isEmpty)

        record.outgoing = [OutgoingAnswers(answers: SurveyAnswers(round, person: "Rosa Klein", answers: []))]
        record.notice(recent, at: now, calendar: calendar)
        #expect(record.openRounds(at: now).isEmpty)
        #expect(record.events?.isEmpty == true, "nothing of it is kept")
    }

    @Test func onlyWhatThePersonSharesIsLookedAt() async throws {
        let record = try await record(
            [waiting("s1", ["kind": "workout"]), waiting("s2", ["kind": "shortSleep", "hours": 6]),
             waiting("s3", ["kind": "reading", "type": weight]), waiting("s4", ["kind": "anytime"]),
             waiting("s5", ["kind": "fullMoon"])],
            items: [item(weight), item(dailySteps)])
        #expect(record.awaited.map(\.kind) == ["reading"])
        #expect(record.logCards.map(\.id) == ["s4"])
        #expect(record.openRounds().isEmpty)
    }

    @Test func aShortNightAndDaysWithoutAWorkout() async throws {
        var record = try await record([
            waiting("s1", ["kind": "shortSleep", "hours": 6]), waiting("s2", ["kind": "noWorkout", "days": 5]),
        ])
        let wake = try at("2026-12-18T06:00:00Z")
        func night(_ hours: Double) -> SleepNight {
            SleepNight(
                day: calendar.startOfDay(for: wake), start: wake.addingTimeInterval(-hours * 3_600), end: wake, inBed: 0,
                stages: [.core: hours * 3_600])
        }
        var recent = RecentHealth()
        for (hours, asked) in [(5.0, true), (6.5, false), (1.0, false)] {
            recent.night = night(hours)
            record.notice(recent, at: wake, calendar: calendar)
            #expect(record.openRounds(at: wake).isEmpty, "they may fall asleep again")
            #expect(record.openRounds(at: wake.addingTimeInterval(3_600)).isEmpty != asked, "\(hours) hours")
        }
        #expect(record.comingRounds(after: wake).isEmpty, "without any workout nothing is known")

        recent.workouts = [.init(start: wake, end: wake)]
        record.notice(recent, at: wake, calendar: calendar)
        #expect(record.comingRounds(after: wake).map(\.opensAt) == [try at("2026-12-23T09:00:00Z")], "10 AM in Rome")
        // Another workout moves it.
        recent.workouts.insert(.init(start: wake, end: wake.addingTimeInterval(86_400)), at: 0)
        record.notice(recent, at: wake, calendar: calendar)
        #expect(record.comingRounds(after: wake).map(\.opensAt) == [try at("2026-12-24T09:00:00Z")])
    }

    @Test func onlyTheBusinessHearsOfAnEvent() async throws {
        let business = Business()
        var recent = RecentHealth()
        recent.readings[weight] = .init(start: Date(), end: Date())
        let seen = recent
        let phone = try await Phone(
            business, asked, joinedAt: Date(timeIntervalSinceNow: -7_200), receivesInbox: true, recentHealth: { seen })
        business.send(["surveys": [waiting("s1", ["kind": "reading", "type": weight]), waiting("s2", ["kind": "anytime"])]], at: 1)
        await phone.sync.checkIn()
        await phone.sync.noticeEvents()
        let record = await phone.sync.record
        let round = try #require(record.openRounds().first)
        let log = SurveyRound(logging: try #require(record.logCards.first))
        business.answerSurveys(with: 503)
        for round in [round, log] {
            await phone.sync.send(SurveyAnswers(round, person: "Rosa Klein", answers: [.init(round.survey.questions[0], .yes(true))]))
        }
        #expect(await phone.sync.record.hasUnsentAnswers)
        business.answerSurveys(with: 200)
        await phone.sync.send(SurveyAnswers(round, person: "Rosa Klein", answers: [.init(round.survey.questions[0], .yes(false))]))
        #expect(await phone.sync.record.hasUnsentAnswers == false)
        let abouts = business.bodies("/v1/surveys").suffix(2).compactMap { ($0["about"] as? [String: Any])?["kind"] as? String }
        #expect(Set(abouts) == ["reading", "anytime"])
        #expect(!business.paths.contains { $0.hasSuffix("/done") })
        #expect(await phone.sync.record.openRounds().isEmpty)
        #expect(await phone.sync.record.logCards.count == 1)
    }

    @Test func aQuestionOfALaterVersionIsNotAsked() async throws {
        let business = Business()
        let phone = try await phone(business)
        business.send(["surveys": [survey([round("r1", "2020-01-01T00:00", "2100-01-01")], kind: "drawing")]], at: 1)
        await phone.sync.checkIn()
        #expect(await phone.sync.record.openRounds().first?.survey.isSupported == false)
    }
}

@Suite struct ReminderPolicyTests {
    private struct Holder: Codable, Equatable { var reminders = ReminderPolicy.standard }

    private func read(_ json: String) throws -> ReminderPolicy {
        try JSONDecoder().decode(Holder.self, from: Data(json.utf8)).reminders
    }

    @Test func nothingSaidIsNotTheSameAsOff() throws {
        #expect(try read("{}") == .standard)
        #expect(try read(#"{"reminders":null}"#) == .off)
        #expect(try read(#"{"reminders":{"afterDays":3,"repeatDays":null}}"#) == ReminderPolicy(afterDays: 3))
        #expect(try read(#"{"reminders":{"afterDays":3,"repeatDays":7}}"#) == ReminderPolicy(afterDays: 3, repeatDays: 7))
        #expect(try read(#"{"reminders":{"afterDays":0,"repeatDays":0}}"#) == ReminderPolicy(afterDays: 1, repeatDays: 1))
    }

    @Test(arguments: [ReminderPolicy.off, .standard, ReminderPolicy(afterDays: 5, repeatDays: 3)])
    func aSavedChoiceReadsBack(_ policy: ReminderPolicy) throws {
        let saved = try JSONEncoder().encode(Holder(reminders: policy))
        #expect(try JSONDecoder().decode(Holder.self, from: saved).reminders == policy)
    }
}

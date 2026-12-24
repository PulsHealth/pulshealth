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
    private var selection = [weight, dailySteps]
    private var calls: [(path: String, body: [String: Any], token: String?)] = []
    private var uploadCount = 0
    /// Runs while PulsHealth answers a check-in, before the answer arrives.
    private var whileAnswering: (@Sendable () -> Void)?

    init() {
        MockURLProtocol.register(host: host) { [self] in answer($0) }
        MockURLProtocol.register(host: sync) { [self] in receive($0) }
    }

    func set(reachable: Bool) { lock.withLock { isReachable = reachable } }
    func whileAnswering(_ action: @escaping @Sendable () -> Void) { lock.withLock { whileAnswering = action } }
    func set(token: String) { lock.withLock { goodToken = token } }
    func refuse(_ status: Int, _ code: String, connection: Bool = false) {
        lock.withLock { refusal = (status, code, connection) }
    }
    func acceptAgain() { lock.withLock { refusal = nil } }
    var uploads: Int { lock.withLock { uploadCount } }
    var paths: [String] { lock.withLock { calls.map(\.path) } }
    func bodies(_ path: String) -> [[String: Any]] { lock.withLock { calls.filter { $0.path == path }.map(\.body) } }

    private func connection() -> [String: Any] {
        [
            "status": "active", "sending": pausedBy == nil, "pausedBy": pausedBy as Any? ?? NSNull(), "covered": true,
            "selection": selection, "agreed": [weight, dailySteps], "historyStart": NSNull(), "endsAt": NSNull(),
            "server": ["url": "https://\(sync)", "user": user, "token": goodToken],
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
            case "/v1/connection/pause": pausedBy = "person"
            case "/v1/connection/resume": pausedBy = nil
            case "/v1/connection/selection": selection = body["selection"] as? [String] ?? []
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
        _ business: Business, _ invitation: MemberInvitation, joinedAt: Date? = nil,
        facts: @escaping @Sendable () async -> Void = {}, onChange: @escaping @Sendable (MemberRecord) -> Void = { _ in }
    ) async throws {
        let application = MemberApplication(
            host: business.host, code: "7KQ2M4XY", review: MemberReview(invitation), knownAs: "Rosa Klein")
        var record = try await MemberSync.join(
            application, client: business.client, memberToken: member, serverToken: server, in: directory)
        if let joinedAt { record.joinedAt = joinedAt }
        sync = MemberSync(
            record: record, directory: directory, memberToken: member, serverToken: server, client: business.client,
            facts: {
                await facts()
                return .init(appVersion: "2.8", iosVersion: "27.0", backgroundRefresh: true)
            },
            accessPolicy: { .free }, hasReadings: { _, _ in nil }, onChange: onChange)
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
    }

    @Test func leavesOtherLinksToWhoeverReadsThem() throws {
        for text in [
            "", "puls://pair?url=x", "https://gym.test/join/7KQ2M4XY", "http://app.example.test/join/7KQ2M4XY",
            "https://app.example.test/", "https://app.example.test/join/7KQ2M4XY/more",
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

import XCTest
@testable import PulsHealth
import PulsHealthSync

@MainActor
final class CollectionTests: XCTestCase {
    func testInvitationRejectsCredentialRedirectAndDuplicates() throws {
        let id = UUID()
        XCTAssertEqual(try CollectionInvitation(url: URL(string: "puls://collection?id=\(id)")!).id, id)
        for link in ["puls://collection?id=\(id)&id=\(id)", "puls://collection?id=\(id)&server=https://example.com", "https://collection?id=\(id)", "puls://collection?id=\(id)&invite=short"] {
            XCTAssertThrowsError(try CollectionInvitation(url: URL(string: link)!))
        }
    }
    func testUnifiedRequestLinksAcceptBothDeliveriesAndRejectOtherHosts() throws {
        let id = UUID(), code = String(repeating: "a", count: 43)
        let base = PulsHealthDatabase.viewerURL.appending(path: "collect/" + id.uuidString).absoluteString
        guard case .collection(let invitation) = try RequestInvitation(base + "#" + code) else {
            return XCTFail("Expected a hosted request")
        }
        XCTAssertEqual(invitation.id, id)
        XCTAssertEqual(invitation.code, code)
        let request = DataRequest(title: "One-time program", requester: "Example group", purpose: "Activity summary", contact: "contact@example.org",
            startDay: DataRequest.day(Date().addingTimeInterval(-86400)), endDay: DataRequest.day(Date()),
            metrics: [.init(type: "HKQuantityTypeIdentifierStepCount", function: .sum)], format: .csv)
        guard case .file(let decoded) = try RequestInvitation(request.link().absoluteString) else {
            return XCTFail("Expected a file request")
        }
        XCTAssertEqual(decoded.title, request.title)
        for link in [base + "#short", base + "?server=https://example.org", base + "/extra", "https://example.org/collect/" + id.uuidString, "puls://pair?id=" + id.uuidString] {
            XCTAssertThrowsError(try RequestInvitation(link))
        }
    }
    func testFixedRequestDatesDecodeAndDetermineHistoryAccess() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let json = """
        {"id":"70000000-0000-4000-8000-000000000001","title":"Study","organizer":"Example","kind":"study","purpose":"Test","contact":"contact@example.org","consentText":"Test","mode":"ongoing","historyDays":30,"durationDays":90,"retentionDays":90,"metrics":[],"version":1,"status":"open","listing":"private","startAt":1794816000000,"endAt":1863072000000}
        """
        var request = try JSONDecoder().decode(CollectionRequest.self, from: Data(json.utf8))
        XCTAssertEqual(request.sharingStart, now.addingTimeInterval(-60 * 86400))
        XCTAssertFalse(request.allowsHistory(.free, now: now))
        XCTAssertTrue(request.allowsHistory(.unrestricted, now: now))
        request.startAt = Int64(now.addingTimeInterval(86400).timeIntervalSince1970 * 1000)
        XCTAssertTrue(request.allowsHistory(.free, now: now))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let midday = calendar.date(from: DateComponents(year: 2026, month: 11, day: 15, hour: 12))!
        let boundary = SyncAccessPolicy.free.earliestDate(now: midday, calendar: calendar)!
        request.startAt = Int64(boundary.timeIntervalSince1970 * 1000)
        XCTAssertTrue(request.allowsHistory(.free, now: midday, calendar: calendar))
        request.startAt! -= 1
        XCTAssertFalse(request.allowsHistory(.free, now: midday, calendar: calendar))
        request.startAt = nil; request.endAt = nil
        XCTAssertTrue(request.allowsHistory(.free, now: now))
    }
    func testCollectionEnvelopeStripsIdentityAndEnforcesDatesAndConsent() throws {
        let type = "HKQuantityTypeIdentifierStepCount", now = Date()
        let metric = CollectionMetric(type: type, function: "raw", required: true, unit: "count")
        let request = CollectionRequest(id: UUID(), title: "Fixture", organizer: "Example", kind: "group", purpose: "Test", contact: "contact@example.test", consentText: "Test", mode: "ongoing", historyDays: 30, durationDays: 30, retentionDays: 30, metrics: [metric], version: 1, status: "open", listing: "private")
        let e = CollectionEnrollment(id: UUID(), request: request, status: "active", metrics: [metric], start: now.addingTimeInterval(-100), end: now.addingTimeInterval(100), generation: 1, consentedAt: now)
        let sample = SyncSample(uuid: UUID(), type: type, kind: .quantity, start: now, end: now, value: 10, unit: "count", sourceName: "PRIVATE", sourceBundleID: "PRIVATE", device: "PRIVATE")
        var outside = sample; outside.start = now.addingTimeInterval(-500)
        var unapproved = sample; unapproved.type = "HKQuantityTypeIdentifierHeartRate"
        let batch = SyncBatch(deviceID: "PRIVATE", type: type, reason: .backfill, samples: [sample,outside,unapproved], deletions: [])
        let envelope = CollectionBatch(batch, enrollment: e)
        XCTAssertEqual(envelope.records.count, 1)
        let data = try JSONEncoder().encode(envelope)
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("PRIVATE"))
        XCTAssertNotEqual(envelope.records[0].key, sample.uuid.uuidString.lowercased())
        XCTAssertNotEqual(CollectionBatch.key(sample.uuid,enrollment: e.id), CollectionBatch.key(sample.uuid,enrollment: UUID()))
        XCTAssertEqual(CollectionBatch.key(sample.uuid,enrollment: e.id), envelope.records[0].key)
    }
    func testScheduledTransportRefusesTransmissionBeforeStart() async throws {
        let start = Date().addingTimeInterval(86400)
        let request = CollectionRequest(id: UUID(), title: "Scheduled", organizer: "Example", kind: "study", purpose: "Test", contact: "contact@example.org", consentText: "Test", mode: "ongoing", historyDays: 30, durationDays: 90, retentionDays: 30, metrics: [], version: 1, status: "open", listing: "private")
        let e = CollectionEnrollment(id: UUID(), request: request, status: "active", metrics: [], start: start, end: start.addingTimeInterval(86400), generation: 1, consentedAt: Date())
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [NoEarlyCollectionProtocol.self]
        let transport = CollectionTransport(enrollment: e, token: "synthetic", configuration: configuration)
        do {
            _ = try await transport.upload(SyncBatch(deviceID: "Fixture", type: "HKQuantityTypeIdentifierStepCount", reason: .backfill, samples: [], deletions: []))
            XCTFail("Scheduled upload must not be acknowledged")
        } catch {
            XCTAssertEqual(error.localizedDescription, "This request’s sharing period has not started.")
        }
        await transport.disable()
    }
    func testAccountErrorsDoNotDescribePersonalDatabaseHealth() {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let sharing = SharingModel(directory: folder)
        sharing.problem = "Unexpected account response"
        XCTAssertNil(sharing.connectionListProblem)
        sharing.requests = [CollectionRequest(id: UUID(), title: "Fixture", organizer: "Example", kind: "group", purpose: "Test", contact: "contact@example.org", consentText: "Test", mode: "ongoing", historyDays: 30, durationDays: 30, retentionDays: 30, metrics: [], version: 1, status: "open", listing: "private")]
        XCTAssertEqual(sharing.connectionListProblem, "Unexpected account response")
    }
    func testConnectionStatesKeepHistoryPauseAndScheduleDistinct() {
        let now = Date()
        let request = CollectionRequest(id: UUID(), title: "Fixture", organizer: "Example", kind: "group", purpose: "Test", contact: "contact@example.org", consentText: "Test", mode: "ongoing", historyDays: 30, durationDays: 90, retentionDays: 30, metrics: [], version: 1, status: "open", listing: "private")
        var e = CollectionEnrollment(id: UUID(), request: request, status: "active", metrics: [], start: now.addingTimeInterval(60), end: now.addingTimeInterval(600), generation: 1, consentedAt: now)
        XCTAssertEqual(ConnectionPresentation.sharing(e, running: false, enabled: true, now: now).label, "Scheduled")
        e.status = "paused"
        XCTAssertEqual(ConnectionPresentation.sharing(e, running: false, enabled: false, now: now).label, "Paused")
        e.status = "active"; e.start = now.addingTimeInterval(-60)
        XCTAssertEqual(ConnectionPresentation.sharing(e, running: true, enabled: true, now: now).label, "Syncing")
        e.lastReceived = now
        XCTAssertEqual(ConnectionPresentation.sharing(e, running: false, enabled: true, now: now).label, "Synced")
        e.status = "stopped"
        XCTAssertEqual(ConnectionPresentation.sharing(e, running: false, enabled: false, now: now).label, "Withdrawn")
    }
    func testDraftSurvivesARestartWithoutCreatingARequest() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = SharingModel(directory: folder)
        XCTAssertFalse(first.creationDraft.isOngoing, "asking once needs no account, so it comes first")
        first.creationDraft.purpose = "Saved draft"
        first.creationDraft.mode = "ongoing"
        first.creationDraft.hasNoEnd = true
        first.creationDraft.metrics = [CollectionMetric(type: "HKQuantityTypeIdentifierStepCount", function: .sum)]
        first.creationDraft.file = FileConnectionDraft()
        first.creationDraft.file?.format = .jsonl
        first.creationDraft.file?.endpoint = "https://example.org/receive"
        try first.saveDraft()
        let restored = SharingModel(directory: folder)
        XCTAssertTrue(restored.hasSavedDraft)
        XCTAssertEqual(restored.creationDraft.name, "Saved draft")
        XCTAssertTrue(restored.creationDraft.isOngoing)
        XCTAssertEqual(restored.creationDraft.hasNoEnd, true)
        XCTAssertEqual(restored.creationDraft.metrics, first.creationDraft.metrics)
        XCTAssertEqual(restored.creationDraft.file?.format, .jsonl)
        XCTAssertEqual(restored.creationDraft.file?.endpoint, "https://example.org/receive")
        XCTAssertTrue(restored.requests.isEmpty)
        try restored.clearDraft()
        XCTAssertFalse(SharingModel(directory: folder).hasSavedDraft)
    }
    func testDraftFromAnOlderVersionKeepsItsTypes() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let json = """
        {"title":"Old title","organizer":"Example","kind":"group","purpose":"Test","contact":"contact@example.org","consent":"","mode":"once","delivery":"file","history":30,"startDate":800000000,"endDate":807776000,"retention":90,"metrics":[],
        "file":{"start":797408000,"end":800000000,"format":"csv","sends":false,"destinationName":"","endpoint":"","metrics":[{"type":"HKQuantityTypeIdentifierStepCount","function":"sum"},{"type":"HKMedicationDoseEventTypeIdentifierMedicationDoseEvent"}]}}
        """
        try Data(json.utf8).write(to: folder.appending(path: "creation-draft.json"))
        let restored = SharingModel(directory: folder)
        XCTAssertTrue(restored.hasSavedDraft)
        XCTAssertEqual(restored.creationDraft.organizer, "Example")
        XCTAssertEqual(restored.creationDraft.metrics, [CollectionMetric(type: "HKQuantityTypeIdentifierStepCount", function: .sum)])
    }
    func testOngoingPeriodCoversWholeDaysOrHasNoEnd() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        func date(_ day: Int, _ hour: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
        }
        func milliseconds(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970 * 1000) }
        let now = date(21, 22)
        var draft = ConnectionDraft()
        draft.startDate = now; draft.endDate = date(24, 9)
        let period = try draft.period(now: now, calendar: calendar)
        XCTAssertEqual(period.startAt, milliseconds(date(21)))
        XCTAssertEqual(period.endAt, milliseconds(date(25)), "the last day counts whole")
        draft.endDate = date(20)
        XCTAssertThrowsError(try draft.period(now: now, calendar: calendar))
        draft.startDate = date(1); draft.endDate = date(20, 23)
        XCTAssertThrowsError(try draft.period(now: now, calendar: calendar), "it is over already")
        draft.hasNoEnd = true
        XCTAssertEqual(try draft.period(now: now, calendar: calendar).endAt, CollectionRequest.noEnd)
    }
    func testPeriodReadsAsDaysAndNamesNoEnd() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        calendar.locale = Locale(identifier: "en_US")
        func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
        }
        let now = date(2026, 12, 21, 22)
        func text(_ start: Date, _ end: Date?) -> String {
            SharingPeriod(start: start, end: end).text(now: now, calendar: calendar)
        }
        XCTAssertEqual(text(date(2026, 12, 21), date(2027, 3, 22)), "Today to Mar 21, 2027")
        XCTAssertEqual(text(date(2026, 12, 21), nil), "From today, until you stop")
        XCTAssertEqual(text(date(2026, 12, 1), nil), "From Dec 1, 2026, until you stop")
        XCTAssertEqual(text(date(2026, 12, 1), date(2026, 12, 2)), "Dec 1, 2026")
        XCTAssertTrue(text(date(2026, 12, 21, 15), date(2027, 3, 21, 9)).contains("9:00"), "a time that is not midnight shows")
        XCTAssertEqual(
            SharingPeriod(start: date(2026, 12, 21), end: nil).text(openEnd: "no end date", now: now, calendar: calendar),
            "From today, no end date")
    }
    func testRequestWithNoEndKeepsGoingAndOlderOnesKeepTheirs() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var request = CollectionRequest(id: UUID(), title: "Fixture", organizer: "Example", kind: "general", purpose: "Test", contact: "contact@example.org", consentText: "Test", mode: "ongoing", historyDays: 30, durationDays: 90, retentionDays: 90, metrics: [], version: 1, status: "open", listing: "private")
        XCTAssertNil(request.period, "an older request counts days from joining")
        request.startAt = Int64(start.timeIntervalSince1970 * 1000); request.endAt = CollectionRequest.noEnd
        XCTAssertTrue(request.hasNoEnd); XCTAssertNil(try XCTUnwrap(request.period).end)
        let e = CollectionEnrollment(id: UUID(), request: request, status: "active", metrics: [], start: start, end: try XCTUnwrap(request.sharingEnd), generation: 1, consentedAt: start)
        XCTAssertNil(e.period.end)
        XCTAssertEqual(ConnectionPresentation.sharing(e, running: false, enabled: true, now: start.addingTimeInterval(20 * 365 * 86400)).label, "Active")
        request.endAt = Int64(start.addingTimeInterval(86400).timeIntervalSince1970 * 1000)
        XCTAssertFalse(request.hasNoEnd); XCTAssertNotNil(request.period?.end)
    }
    func testRequestThatSetsNoTimeForKeepingDataSaysSo() {
        var request = CollectionRequest(id: UUID(), title: "Fixture", organizer: "Example", kind: "general", purpose: "Test", contact: "contact@example.org", consentText: "Test", mode: "ongoing", historyDays: 30, durationDays: 90, retentionDays: 90, metrics: [], version: 1, status: "open", listing: "private")
        XCTAssertFalse(request.hasOpenRetention)
        XCTAssertTrue(request.privacyNotes.contains { $0.contains("for 90 days") })
        XCTAssertTrue(request.withdrawalNote.contains("90 days"))
        request.retentionDays = CollectionRequest.openRetention
        XCTAssertTrue(request.privacyNotes.contains { $0.hasPrefix("No time is set") && $0.hasSuffix("theirs to keep or delete.") })
        for text in request.privacyNotes + [request.withdrawalNote] {
            XCTAssertFalse(text.contains("days after"), "a hundred years is how it is stored, not what anyone reads")
        }
        var draft = ConnectionDraft()
        XCTAssertEqual(draft.retention, 90, "a set time stays the usual choice")
        XCTAssertTrue(draft.consentText.contains("for 90 days"))
        draft.retention = CollectionRequest.openRetention
        XCTAssertTrue(draft.consentText.contains("No time is set"))
        XCTAssertFalse(draft.consentText.contains("36500"))
    }
    func testRequestThatNamesNoOneReadsWell() {
        var request = CollectionRequest(id: UUID(), title: DataRequest.title(from: DataRequest.noName), organizer: DataRequest.noName, kind: "general", purpose: DataRequest.notGiven, contact: DataRequest.notGiven, consentText: "Test", mode: "ongoing", historyDays: 30, durationDays: 90, retentionDays: 90, metrics: [], version: 1, status: "open", listing: "private")
        XCTAssertTrue(request.agreement.contains("whoever made this request can download it. Continue only if you know who sent it to you."))
        for text in request.privacyNotes + [request.agreement, request.withdrawalNote] {
            XCTAssertFalse(text.contains(DataRequest.noName) || text.contains(DataRequest.notGiven), text)
        }
        XCTAssertFalse(request.withdrawalNote.contains("Ask "), "they left no way to reach them")
        request.organizer = "Example"; request.contact = "contact@example.org"
        XCTAssertTrue(request.withdrawalNote.hasSuffix("Ask Example about copies they downloaded."))
        XCTAssertTrue(request.agreement.contains("Example can download it."))
        XCTAssertFalse(request.agreement.contains("Continue only if"))
        var draft = ConnectionDraft()
        XCTAssertEqual(draft.consentText, "PulsHealth keeps each reading for 90 days after it arrives. You can stop at any time, and ask in the app for what you sent to be deleted.")
        draft.organizer = "Example"; draft.purpose = "A walk together"; draft.consent = "Only me"
        XCTAssertEqual(draft.consentText, "What it’s for: A walk together\nWho can see your data: Only me\nPulsHealth keeps each reading for 90 days after it arrives. You can stop at any time, and ask in the app for what you sent to be deleted.")
    }
    func testRestartPreservesRawAndAggregateProgress() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let type = "HKQuantityTypeIdentifierStepCount", now = Date(timeIntervalSince1970: 1_800_000_000)
        let metrics = [CollectionMetric(type: type, function: "raw", required: true, unit: "count"),
                       CollectionMetric(type: type, function: "sum", required: true, unit: "count")]
        let request = CollectionRequest(id: UUID(), title: "Fixture", organizer: "Example", kind: "group", purpose: "Test", contact: "contact@example.test", consentText: "Test", mode: "ongoing", historyDays: 30, durationDays: 30, retentionDays: 30, metrics: metrics, version: 1, status: "open", listing: "private")
        let e = CollectionEnrollment(id: UUID(), request: request, status: "active", metrics: metrics, start: now.addingTimeInterval(-86400), end: now.addingTimeInterval(86400), generation: 1, consentedAt: now)
        let original = SyncStateStore(directory: folder, tokenStore: InMemoryTokenStore())
        await SharingModel.configureStore(original, enrollment: e)
        let aggregate = await original.configuration.aggregates[0].id
        await original.update(type) { $0.backfillComplete = true; $0.lastError = nil }
        await original.updateAggregate(aggregate) { $0.computedThrough = now }
        await original.persistNow()
        let reloaded = SyncStateStore(directory: folder, tokenStore: InMemoryTokenStore())
        await SharingModel.configureStore(reloaded, enrollment: e)
        let raw = await reloaded.state(for: type)
        let aggregateState = await reloaded.aggregateState(for: aggregate)
        let config = await reloaded.configuration
        XCTAssertTrue(raw.backfillComplete)
        XCTAssertEqual(aggregateState.computedThrough, now)
        XCTAssertEqual(config.aggregates[0].id, aggregate)
    }

}

private final class NoEarlyCollectionProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        XCTFail("Scheduled collection reached the network before its start")
        client?.urlProtocol(self, didFailWithError: URLError(.cancelled))
    }
    override func stopLoading() {}
}

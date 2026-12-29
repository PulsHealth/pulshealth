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
        let request = CollectionRequest(id: UUID(), title: "Fixture", organizer: "Example", kind: "group", purpose: "Test", contact: "contact@example.org", consentText: "Test", mode: "ongoing", historyDays: 30, durationDays: 30, retentionDays: 30, metrics: [], version: 1, status: "open", listing: "private")
        sharing.enrollments = [CollectionEnrollment(
            id: UUID(), request: request, status: "active", metrics: [], start: Date(), end: Date(), generation: 1,
            consentedAt: Date())]
        XCTAssertEqual(sharing.connectionListProblem, "Unexpected account response")
    }
    /// Making a link ends with the link: the app never lists one's own requests.
    func testRequestsOnesOwnAccountMadeAreLeftOut() throws {
        let list = try JSONDecoder().decode(CollectionList.self, from: Data(#"""
        {"requests":[{"id":"70000000-0000-4000-8000-000000000001","title":"Mine","participantCount":0}],"enrollments":[]}
        """#.utf8))
        XCTAssertTrue(list.enrollments.isEmpty)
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
    /// Removing works offline and counts at once; the server is told later, once.
    func testRemovingAConnectionStopsItAndTellsTheServerLater() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let request = CollectionRequest(id: UUID(), title: "Fixture", organizer: "Example", kind: "general", purpose: "Test", contact: "contact@example.org", consentText: "Test", mode: "ongoing", historyDays: 30, durationDays: 90, retentionDays: 90, metrics: [], version: 1, status: "open", listing: "private")
        let e = CollectionEnrollment(id: UUID(), request: request, status: "active", metrics: [], start: Date(), end: Date().addingTimeInterval(86_400), generation: 1, consentedAt: Date(), deletionStatus: "requested")
        CollectionServiceFixture.reset(e)
        defer { CollectionServiceFixture.reset(nil) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CollectionServiceFixture.self]
        func model() -> SharingModel {
            SharingModel(directory: folder, account: UserAccount(credentials: InMemoryTokenStore(token: "fixture-account-session"), session: URLSession(configuration: configuration)))
        }
        let sharing = model()
        await sharing.refresh()
        XCTAssertEqual(sharing.enrollments.map(\.status), ["active"], sharing.problem ?? "")

        CollectionServiceFixture.isOffline = true
        await sharing.removeConnection(e)
        XCTAssertTrue(sharing.hiddenConnections.contains(e.id))
        XCTAssertFalse(sharing.isEnabled(e.id))
        XCTAssertNil(sharing.problem, "it is gone here, and the rest is tried again")
        XCTAssertEqual(CollectionServiceFixture.enrollment?.status, "active")

        // The next launch, online again, without opening Connections.
        CollectionServiceFixture.isOffline = false
        let next = model()
        await next.catchUp()
        XCTAssertEqual(CollectionServiceFixture.enrollment?.status, "stopped")
        XCTAssertEqual(CollectionServiceFixture.enrollment?.deletionStatus, "requested", "what was asked for stays asked for")
        XCTAssertTrue(next.hiddenConnections.contains(e.id))
        await next.catchUp()
        XCTAssertEqual(CollectionServiceFixture.stops, 1, "told once")
    }
    func testRemovingAConnectionSaysWhatHappens() {
        let request = CollectionRequest(id: UUID(), title: "Fixture", organizer: "Example", kind: "general", purpose: "Test", contact: "contact@example.org", consentText: "Test", mode: "ongoing", historyDays: 30, durationDays: 90, retentionDays: 90, metrics: [], version: 1, status: "open", listing: "private")
        var e = CollectionEnrollment(id: UUID(), request: request, status: "active", metrics: [], start: Date(), end: Date(), generation: 1, consentedAt: Date())
        XCTAssertTrue(e.removalNote.hasPrefix("Nothing more is sent."))
        e.deletionStatus = "requested"
        XCTAssertEqual(e.removalNote, "Nothing more is sent. Your request to delete what you sent stays open.")
        e.status = "stopped"; e.deletionStatus = nil
        XCTAssertEqual(e.removalNote, "Copies that were sent stay where they are.")
    }
    func testAnOldRequestDraftIsRemoved() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "creation-draft.json")
        try Data("{}".utf8).write(to: file)
        _ = SharingModel(directory: folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }
    func testAFileRequestHoldsWhatWasChosen() throws {
        var draft = RequestDraft()
        draft.isOnce = true
        draft.raw = ["HKQuantityTypeIdentifierHeartRate"]
        draft.aggregates = [try XCTUnwrap(AggregateConfig.dailyDefault(for: "HKQuantityTypeIdentifierStepCount"))]
        draft.name = String(repeating: "é", count: 60)
        draft.message = "For our running challenge"
        let request = try DataRequest.parse(draft.fileLink(to: .file).absoluteString)
        XCTAssertEqual(request.requester, String(repeating: "é", count: 40), "80 bytes fit")
        XCTAssertEqual(request.purpose, "For our running challenge")
        XCTAssertEqual(request.startDay, DataRequest.day(draft.firstDay))
        XCTAssertEqual(request.endDay, DataRequest.day(draft.lastDay))
        XCTAssertEqual(Set(request.metrics.map(\.type)), draft.raw.union(["HKQuantityTypeIdentifierStepCount"]))
        XCTAssertEqual(request.version, 1, "an older app can answer it")
        XCTAssertNil(request.destination)
        XCTAssertNil(request.email)
        XCTAssertTrue(request.isZipped)

        XCTAssertThrowsError(try draft.fileLink(to: .upload))
        draft.endpoint = "https://example.org/receive"
        XCTAssertEqual(try DataRequest.parse(draft.fileLink(to: .upload).absoluteString).destination?.url.host(), "example.org")
        XCTAssertNil(draft.fileProblem)

        let highest = AggregateConfig(
            typeIdentifier: "HKQuantityTypeIdentifierHeartRate", function: .max, intervalUnit: .hour)
        draft.aggregates.append(highest)
        XCTAssertNil(draft.fileProblem)
        let both = try DataRequest.parse(draft.fileLink(to: .file).absoluteString)
        XCTAssertEqual(both.version, 2, "an older app would send daily values instead")
        XCTAssertEqual(both.detail(for: "HKQuantityTypeIdentifierHeartRate"), "Every reading, and the highest of each hour")
        XCTAssertTrue(both.selection().aggregates.contains { $0.seriesIdentity == highest.seriesIdentity })
    }
    func testARequestStartsWithWhatTheExportHas() throws {
        let calendar = Calendar.current
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 6, day: 20, hour: 15)))
        func day(_ month: Int, _ day: Int) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
        }
        var export = ExportDraft(now: now)
        let steps = try XCTUnwrap(AggregateConfig.dailyDefault(for: "HKQuantityTypeIdentifierStepCount"))
        var twoDays = steps
        twoDays.intervalValue = 2
        export.types = ["HKQuantityTypeIdentifierHeartRate", HealthTypeCatalog.workoutIdentifier]
        export.aggregates = [steps, twoDays]
        export.includeWorkoutRoutes = true
        export.includeWorkoutEnhancedData = true
        export.format = .json
        export.csvOptions.readableTypeNames = true

        var draft = RequestDraft()
        draft.name = "Sam"
        draft.destination = .pulsHealth
        draft.fill(from: export, now: now)
        XCTAssertTrue(draft.isOnce)
        XCTAssertEqual(draft.destination, .file)
        XCTAssertEqual(draft.name, "Sam")
        XCTAssertEqual(draft.raw, export.types)
        XCTAssertEqual(draft.aggregates, [steps], "a request can't name two days")
        XCTAssertTrue(draft.includesEnhancedWorkouts)
        XCTAssertFalse(draft.includesRoutes, "nobody is asked for routes by accident")
        XCTAssertEqual(draft.format, .json)
        XCTAssertEqual(draft.csvOptions, export.csvOptions)
        XCTAssertEqual(draft.firstDay, export.dates(now: now).start)
        XCTAssertEqual(draft.lastDay, try day(6, 20))

        export.range = .allTime
        draft.destination = .email
        draft.fill(from: export, now: now)
        XCTAssertEqual(DataRequest.day(draft.firstDay), "2000-01-01")
        XCTAssertEqual(draft.destination, .email, "a file already")

        export.customRange = true
        export.customDays = 14
        draft.fill(from: export, now: now)
        XCTAssertEqual(draft.firstDay, export.dates(now: now).start, "a number of days becomes dates")
        XCTAssertEqual(draft.lastDay, try day(6, 20))

        export.countsDays = false
        export.customStart = try day(3, 1)
        export.customEnd = try day(4, 1)
        draft.fill(from: export, now: now)
        XCTAssertEqual(draft.firstDay, try day(3, 1))
        XCTAssertEqual(draft.lastDay, try day(3, 31), "the last day is included")
    }
    func testAFileRequestCanNameAnEmailAndEveryFileOption() throws {
        var draft = RequestDraft()
        draft.isOnce = true
        draft.raw = [HealthTypeCatalog.workoutIdentifier]
        draft.includesRoutes = true
        draft.includesEnhancedWorkouts = false
        for typed in ["", "sam", "sam@example", "sam@example.com,kim@example.com"] {
            draft.email = typed
            XCTAssertThrowsError(try draft.fileLink(to: .email), typed)
        }
        draft.email = " sam@example.com "
        draft.csvOptions.dateFormat = .iso8601
        draft.csvOptions.readableTypeNames = true
        draft.csvOptions.rowsPerFile = 100_000
        draft.zipped = false
        let link = try draft.fileLink(to: .email)
        XCTAssertEqual(link.host(), "pulshealth.com", "can be tapped in any message")
        XCTAssertTrue(RequestInvitation.isRequest(link))
        let request = try DataRequest.parse(link.absoluteString)
        XCTAssertEqual(request.email, "sam@example.com")
        XCTAssertEqual(request.contact, "sam@example.com")
        XCTAssertEqual(request.csvOptions, draft.csvOptions)
        XCTAssertFalse(request.isZipped)
        XCTAssertTrue(request.selection().includeWorkoutRoutes)
        XCTAssertFalse(request.selection().includeWorkoutEnhancedData)
        XCTAssertNil(try DataRequest.parse(draft.fileLink(to: .file).absoluteString).email)

        draft.csvOptions.layout = .dailySummary
        XCTAssertNotNil(draft.fileProblem, "a summary of days needs a value a day")
        draft.format = .json
        XCTAssertNil(draft.fileProblem)
        XCTAssertNil(try DataRequest.parse(draft.fileLink(to: .file).absoluteString).csvOptions)
    }
    func testACopyNeedsDaysForItsLongestPeriod() throws {
        var draft = RequestDraft()
        draft.isOnce = true
        let calendar = Calendar.gregorianCurrent
        draft.firstDay = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: 15)))
        draft.lastDay = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 30, hour: 9)))
        draft.aggregates = [AggregateConfig(
            typeIdentifier: "HKQuantityTypeIdentifierStepCount", function: .sum, intervalUnit: .month)]
        XCTAssertEqual(draft.daysProblem, "A monthly value needs a whole month. Choose more days.")
        draft.lastDay = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 31, hour: 9)))
        XCTAssertNil(draft.daysProblem)
        draft.lastDay = draft.firstDay
        draft.isOnce = false
        XCTAssertNil(draft.daysProblem, "a sync goes on")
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
        XCTAssertTrue(request.privacyNotes.contains { $0.hasPrefix("No time is set") && $0.hasSuffix("They decide whether to keep or delete the copies they download.") })
        for text in request.privacyNotes + [request.withdrawalNote] {
            XCTAssertFalse(text.contains("days after"), "a hundred years is how it is stored, not what anyone reads")
        }
    }
    func testRequestThatNamesNoOneReadsWell() {
        var request = CollectionRequest(id: UUID(), title: DataRequest.title(from: DataRequest.noName), organizer: DataRequest.noName, kind: "general", purpose: DataRequest.notGiven, contact: DataRequest.notGiven, consentText: "Test", mode: "ongoing", historyDays: 30, durationDays: 90, retentionDays: 90, metrics: [], version: 1, status: "open", listing: "private")
        XCTAssertTrue(request.agreement.contains("whoever made this request, who is responsible for your data."))
        XCTAssertTrue(request.privacyNotes.contains { $0.contains("PulsHealth stores what you send, and whoever made this request can download it.") })
        for text in request.privacyNotes + [request.agreement, request.withdrawalNote] {
            XCTAssertFalse(text.contains(DataRequest.noName) || text.contains(DataRequest.notGiven), text)
        }
        XCTAssertFalse(request.withdrawalNote.contains("Ask "), "they left no way to reach them")
        request.organizer = "Example"; request.contact = "contact@example.org"
        XCTAssertTrue(request.withdrawalNote.hasSuffix("Ask Example about copies they downloaded."))
        XCTAssertTrue(request.agreement.contains("share this with Example, who"))
        let kept = "No time is set for how long PulsHealth keeps your data. You can stop at any time, and ask in the app for what you sent to be deleted."
        XCTAssertEqual(CollectionRequest.consentText(purpose: nil), kept)
        XCTAssertEqual(CollectionRequest.consentText(purpose: "A walk together"), "What it’s for: A walk together\n" + kept)
    }
    /// The standard text is in the language of whoever asks, their own words
    /// stay as typed, and nothing of it is changed for the person who gets it.
    func testWhatPeopleAgreeToIsInTheLanguageOfWhoeverAsks() {
        let before = AppLanguage.choice
        defer { AppLanguage.choose(before) }
        AppLanguage.choose("de")
        let sent = CollectionRequest.consentText(purpose: "A walk together")
        XCTAssertEqual(sent, "Zweck: A walk together\nEs ist nicht festgelegt, wie lange PulsHealth deine Daten aufbewahrt. Du kannst jederzeit aufhören und in der App verlangen, dass gelöscht wird, was du gesendet hast.")
        AppLanguage.choose("fr")
        let request = CollectionRequest(id: UUID(), title: "Fixture", organizer: "Example", kind: "general", purpose: "Test", contact: "contact@example.org", consentText: sent, mode: "ongoing", historyDays: 30, durationDays: 90, retentionDays: 90, metrics: [], version: 1, status: "open", listing: "private")
        XCTAssertEqual(request.consentText, sent)
    }
    /// Every kind of value, period and device, written as the server's own tests
    /// expect them (`web/lib/collections/periods.fixture.json`).
    func testEveryPeriodAndDeviceIsWrittenAsTheServerReadsIt() throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../web/lib/collections/periods.fixture.json").standardized
        let data = try Data(contentsOf: file)
        struct Fixture: Decodable { var metrics: [CollectionMetric] }
        let metrics = try JSONDecoder().decode(Fixture.self, from: data).metrics
        let expected = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: [NSDictionary]])
        func written(_ value: some Encodable) throws -> Any {
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
        }
        XCTAssertEqual(metrics.count, 96)
        XCTAssertEqual(try written(metrics) as? [NSDictionary], expected["metrics"], "agreed to as it was asked")

        let start = Date(timeIntervalSince1970: 1_772_323_200)
        let aggregates = metrics.map {
            AggregateConfig(
                typeIdentifier: $0.type, function: AggregateFunction(rawValue: $0.function)!,
                intervalUnit: $0.interval ?? .day, deviceFilter: $0.devices ?? .all)
        }
        XCTAssertEqual(aggregates.map { CollectionMetric($0) }, metrics)
        let request = fixture(metrics)
        let e = CollectionEnrollment(id: UUID(), request: request, status: "active", metrics: metrics, start: start, end: Date(timeIntervalSince1970: 1_900_000_000), generation: 1, consentedAt: start)
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .gmt
        let rows = aggregates.enumerated().map { index, a in
            AggregateSampleRow(
                type: a.typeIdentifier, function: a.function, intervalValue: 1, intervalUnit: a.intervalUnit,
                deviceFilter: a.deviceFilter, bucketStart: start,
                bucketEnd: calendar.date(byAdding: a.intervalComponents, to: start)!,
                value: Double(index) + 1.5, unit: a.unitString)
        }
        let batch = SyncBatch(deviceID: "PRIVATE", type: metrics[0].type, reason: .backfill, samples: [], deletions: [], aggregates: rows)
        XCTAssertEqual(try written(CollectionBatch(batch, enrollment: e).records) as? [NSDictionary], expected["records"])

        // Only what was agreed to leaves: not another period, device or length.
        var narrow = e
        narrow.metrics = metrics.filter { $0.id == "HKQuantityTypeIdentifierRespiratoryRate:average:month" }
        XCTAssertEqual(CollectionBatch(batch, enrollment: narrow).records.map(\.interval), [.month])
        var two = batch
        two.aggregates = rows.map { var row = $0; row.intervalValue = 2; return row }
        XCTAssertTrue(CollectionBatch(two, enrollment: e).records.isEmpty)
    }
    func testWeeksAndMonthsCountFromTheFirstWholeDay() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let calendar = Calendar.current
        let midnight = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
        let next = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: midnight))
        XCTAssertEqual(SharingModel.firstMidnight(from: midnight), midnight)
        let joined = midnight.addingTimeInterval(9 * 3_600)
        let metrics = [AggregateIntervalUnit.hour, .day, .week, .month].map {
            CollectionMetric(AggregateConfig(typeIdentifier: "HKQuantityTypeIdentifierRespiratoryRate", function: .average, intervalUnit: $0))
        }
        let e = CollectionEnrollment(id: UUID(), request: fixture(metrics), status: "active", metrics: metrics, start: joined, end: .distantFuture, generation: 1, consentedAt: joined)
        let store = SyncStateStore(directory: folder, tokenStore: InMemoryTokenStore())
        await SharingModel.configureStore(store, enrollment: e)
        let first = await store.configuration.aggregates
        XCTAssertEqual(first.map(\.intervalUnit), [.hour, .day, .week, .month])
        XCTAssertEqual(first.map(\.startDate), [joined, joined, next, next], "a month from before joining would never be sent")
        await SharingModel.configureStore(store, enrollment: e)
        let second = await store.configuration.aggregates
        XCTAssertEqual(second, first, "each period keeps its own progress")
    }
    /// What 2.6 stored for someone who joined, which has no period or device.
    func testEarlierRequestsStayDailyWithoutNewFields() throws {
        let json = #"{"function":"sum","required":true,"type":"HKQuantityTypeIdentifierStepCount","unit":"count"}"#
        let metric = try JSONDecoder().decode(CollectionMetric.self, from: Data(json.utf8))
        XCTAssertEqual(metric.id, "HKQuantityTypeIdentifierStepCount:sum")
        XCTAssertEqual(metric.detail, "One total a day")
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(String(decoding: try encoder.encode(metric), as: UTF8.self), json)
        XCTAssertEqual(fixture([metric]).privacyNotes.last, "Daily numbers cover finished days only.")
        let monthly = CollectionMetric(AggregateConfig(typeIdentifier: metric.type, function: .sum, intervalUnit: .month, deviceFilter: .watch))
        XCTAssertEqual(monthly.detail, "One total a month from Apple Watch")
        XCTAssertEqual(fixture([metric, monthly]).privacyNotes.last, "Aggregates cover finished hours, days, weeks or months only.")
    }
    private func fixture(_ metrics: [CollectionMetric]) -> CollectionRequest {
        CollectionRequest(id: UUID(), title: "Fixture", organizer: "Example", kind: "group", purpose: "Test", contact: "contact@example.test", consentText: "Test", mode: "ongoing", historyDays: 30, durationDays: 30, retentionDays: 30, metrics: metrics, version: 1, status: "open", listing: "private")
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

/// The account's profile and its one connection, as the service answers.
private final class CollectionServiceFixture: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var enrollment: CollectionEnrollment?
    nonisolated(unsafe) static var isOffline = false
    nonisolated(unsafe) static var stops = 0
    static func reset(_ e: CollectionEnrollment?) { enrollment = e; isOffline = false; stops = 0 }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard !Self.isOffline, let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return
        }
        var body = Data(#"{"userID":"5ea4d000-0000-4000-8000-0000000000aa","name":null,"email":"person@example.test","dateOfBirth":null,"biologicalSex":null}"#.utf8)
        if url.lastPathComponent == "collections", let e = Self.enrollment {
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .millisecondsSince1970
            if sentBody.contains(#""stop""#) { Self.stops += 1; Self.enrollment?.status = "stopped" }
            if sentBody.contains(#""list""#) {
                body = (try? encoder.encode(["result": ["enrollments": [e]]])) ?? Data()
            } else {
                body = (try? encoder.encode(["result": Self.enrollment])) ?? Data()
            }
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}

    private var sentBody: String {
        guard let stream = request.httpBodyStream else { return String(decoding: request.httpBody ?? Data(), as: UTF8.self) }
        stream.open(); defer { stream.close() }
        var data = Data(), buffer = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 { data.append(contentsOf: buffer[..<count]) }
        return String(decoding: data, as: UTF8.self)
    }
}

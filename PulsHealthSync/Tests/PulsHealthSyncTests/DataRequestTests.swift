import Foundation
import Testing
@testable import PulsHealthSync

struct DataRequestTests {
    let now = Date(timeIntervalSince1970: 1_791_417_600) // fixed October 2026
    func request() -> DataRequest {
        DataRequest(title: "Sleep and steps", requester: "Example team", purpose: "Monthly activity",
            contact: "study@example.org", startDay: "2026-09-01", endDay: "2026-09-30",
            metrics: [.init(type: "HKCategoryTypeIdentifierSleepAnalysis"),
                      .init(type: "HKQuantityTypeIdentifierStepCount", function: .sum)], now: now)
    }
    @Test(arguments: [ExportFormat.json, .jsonl])
    func detailedFormatsRoundTripAndPermitECG(_ format: ExportFormat) throws {
        var r = request()
        r.format = format
        r.metrics = [.init(type: HealthTypeCatalog.electrocardiogramIdentifier)]
        try r.validate(now: now)
        let parsed = try DataRequest.parse(r.link(now: now).absoluteString, now: now)
        #expect(parsed.format == format)
        #expect(parsed.metrics == r.metrics)
    }

    @Test func linkRoundTripAndScope() throws {
        let original = request(), parsed = try DataRequest.parse(original.link(now: now).absoluteString, now: now)
        #expect(parsed == original)
        #expect(parsed.selection().types == ["HKCategoryTypeIdentifierSleepAnalysis"])
        #expect(parsed.selection().aggregates.count == 1)
        #expect(parsed.selection().aggregates[0].function == .sum)
        #expect(!parsed.selection().includeWorkoutRoutes)
        #expect(!parsed.selection().includeWorkoutEnhancedData)
    }
    @Test func theWebAddressHoldsTheSameRequest() throws {
        let original = request(), link = try original.webLink(now: now)
        #expect(link.absoluteString.hasPrefix("https://pulshealth.com/request/#data="))
        #expect(DataRequest.recognizes(link))
        #expect(try DataRequest.recognizes(original.link(now: now)))
        #expect(try DataRequest.parse(link.absoluteString, now: now) == original)
        for other in ["https://pulshealth.com/requests/#data=a", "https://example.com/request/#data=a",
                      "http://pulshealth.com/request/#data=a", "https://pulshealth.com/request/", "puls://pair?data=a"] {
            #expect(!DataRequest.recognizes(URL(string: other)!), "\(other)")
        }
        #expect(throws: DataRequest.Invalid.self) { try DataRequest.parse(link.absoluteString + "&destination=x", now: now) }
    }
    @Test func namesOneEmailAddressAndNoServerBesideIt() throws {
        var r = request()
        r.email = "sam@example.com"
        #expect(try DataRequest.parse(r.link(now: now).absoluteString, now: now).email == "sam@example.com")
        for bad in ["", "sam", "sam@example", "a@example.com,b@example.com", "Sam <a@example.com>", "a@example.com\nBcc: b@example.com"] {
            r.email = bad
            #expect(throws: DataRequest.Invalid.self, "\(bad)") { try r.validate(now: now) }
        }
        r.email = "sam@example.com"
        r.destination = .init(name: "Team", url: URL(string: "https://example.org/upload")!)
        #expect(throws: DataRequest.Invalid.self) { try r.validate(now: now) }
    }
    @Test func theFileIsWrittenAsTheRequestSays() throws {
        var options = ExportCSVOptions()
        options.dateFormat = .iso8601; options.layout = .dailySummary; options.includeMetadata = true
        func make(_ options: ExportCSVOptions, format: ExportFormat = .csv, zipped: Bool = true, upload: Bool = false) -> DataRequest {
            DataRequest(title: "T", requester: "R", purpose: "P", contact: "C", startDay: "2026-09-01", endDay: "2026-09-30",
                metrics: [.init(type: HealthTypeCatalog.workoutIdentifier), .init(type: "HKQuantityTypeIdentifierStepCount", function: .sum)],
                format: format, destination: upload ? .init(name: "Team", url: URL(string: "https://example.org/upload")!) : nil,
                csvOptions: options, zipped: zipped, workouts: ["routes", "enhanced"], now: now)
        }
        let asked = try DataRequest.parse(make(options, zipped: false).link(now: now).absoluteString, now: now)
        #expect(asked.csvOptions == options)
        #expect(!asked.isZipped)
        #expect(asked.selection().includeWorkoutRoutes && asked.selection().includeWorkoutEnhancedData)
        #expect(asked.privacyNotes(now: now).contains { $0.contains("They are CSV files") })
        #expect(make(options, zipped: false, upload: true).isZipped, "an upload is always one ZIP")
        #expect(make(options, format: .json).csvOptions == nil)
        #expect(make(ExportCSVOptions()).csvOptions == nil && make(ExportCSVOptions()).zipped == nil)

        #expect(!asked.answered(without: [DataRequest.routes]).asksForRoutes)
        #expect(asked.answered(without: [DataRequest.routes]).selection().includeWorkoutEnhancedData)
        #expect(asked.answered(without: [HealthTypeCatalog.workoutIdentifier]).workouts == nil)
        let withoutSteps = asked.answered(without: ["HKQuantityTypeIdentifierStepCount"])
        #expect(withoutSteps.csvOptions?.layout == .datasets, "a summary of days needs a value a day")
        #expect(withoutSteps.csvOptions?.dateFormat == .iso8601)
        options.rowsPerFile = 1
        #expect(throws: DataRequest.Invalid.self) { try make(options).validate(now: now) }
    }
    /// Version 1 has no periods: an app that knows only it would send daily values.
    @Test func anotherPeriodNeedsVersion2() throws {
        let heart = "HKQuantityTypeIdentifierHeartRate"
        func make(_ metrics: [DataRequest.Metric]) -> DataRequest {
            DataRequest(title: "T", requester: "R", purpose: "P", contact: "C", startDay: "2026-09-01",
                endDay: "2026-09-30", metrics: metrics, now: now)
        }
        #expect(make([.init(type: heart, function: .max, interval: .day, devices: .all)]).version == 1)
        #expect(make([.init(type: heart), .init(type: heart, function: .max)]).version == 2)
        var hourly = make([
            .init(type: heart, function: .max, interval: .hour, devices: .watch), .init(type: heart, function: .max),
        ])
        #expect(hourly.version == 2)
        let parsed = try DataRequest.parse(hourly.link(now: now).absoluteString, now: now)
        #expect(parsed == hourly)
        #expect(parsed.selection().aggregates.map(\.intervalUnit) == [.hour, .day])
        #expect(parsed.answered(without: [heart]).metrics.isEmpty)
        hourly.version = 1
        #expect(throws: DataRequest.Invalid.self) { try hourly.validate(now: now) }
        #expect(throws: DataRequest.Invalid.self) {
            try make([.init(type: heart, function: .max, interval: .minute)]).validate(now: now)
        }
        #expect(throws: DataRequest.Invalid.self) {
            try make([.init(type: heart, function: .max), .init(type: heart, function: .max)]).validate(now: now)
        }
        #expect(throws: DataRequest.Invalid.self) { try make([.init(type: heart, interval: .hour)]).validate(now: now) }
    }

    @Test func datesIncludeLastDayAndRespectDST() throws {
        var r = request(); r.startDay = "2026-03-08"; r.endDay = "2026-03-08"
        let range = try r.bounds(timeZone: TimeZone(identifier: "America/Los_Angeles")!)
        #expect(range.end.timeIntervalSince(range.start) == 23 * 3600)
        r.startDay = "2026-11-01"; r.endDay = "2026-11-01"
        let fall = try r.bounds(timeZone: TimeZone(identifier: "America/Los_Angeles")!)
        #expect(fall.end.timeIntervalSince(fall.start) == 25 * 3600)
        r.startDay = "2026-02-30"
        #expect(throws: (any Error).self) { try r.bounds() }
    }
    @Test func unfinishedDailyAggregateRequiresPartialReviewInParticipantTimeZone() {
        let utc = TimeZone(secondsFromGMT: 0)!
        let losAngeles = TimeZone(identifier: "America/Los_Angeles")!
        // 2026-09-30 01:00 UTC is still September 29 in Los Angeles.
        let instant = Date(timeIntervalSince1970: 1_790_730_000)
        var r = request()
        r.endDay = "2026-09-29"
        #expect(r.completionIssues(now: instant, timeZone: utc).isEmpty)
        #expect(r.completionIssues(now: instant, timeZone: losAngeles).count == 1)
        r.metrics = [.init(type: "HKQuantityTypeIdentifierStepCount")]
        #expect(r.completionIssues(now: instant, timeZone: losAngeles).isEmpty)
    }
    @Test func anOldLinkSaysThatItHasExpired() throws {
        let original = request(), link = try original.link(now: now).absoluteString
        for (days, works) in [(29.0, true), (30, false), (400, false)] {
            let later = now.addingTimeInterval(days * 86_400)
            if works {
                #expect(try DataRequest.parse(link, now: later) == original)
            } else {
                let error = #expect(throws: DataRequest.Invalid.self) { try DataRequest.parse(link, now: later) }
                #expect(error?.message == "This request has expired. Ask for a new link.")
            }
        }
    }
    @Test func rejectsFutureUnsupportedAndOversizedRequests() throws {
        var r = request()
        r.expiresAt = now.addingTimeInterval(400 * 86_400)
        #expect(throws: (any Error).self) { try r.validate(now: now) }
        r = request(); r.version = 3
        #expect(throws: (any Error).self) { try r.validate(now: now) }
        r = request(); r.endDay = "2099-01-01"
        #expect(throws: (any Error).self) { try r.validate(now: now) }
        r = request(); r.metrics = [.init(type: "unknown")]
        #expect(throws: (any Error).self) { try r.validate(now: now) }
        r = request(); r.metrics[1].function = .average
        #expect(throws: (any Error).self) { try r.validate(now: now) }
        r = request(); r.metrics.append(r.metrics[0])
        #expect(throws: (any Error).self) { try r.validate(now: now) }
        #expect(throws: (any Error).self) { try DataRequest.parse(String(repeating: "a", count: 10_000), now: now) }
        let link = try request().link(now: now).absoluteString
        for suffix in ["&data=bad", "#fragment", "&destination=https://evil.example"] {
            #expect(throws: (any Error).self) { try DataRequest.parse(link + suffix, now: now) }
        }
    }
    @Test func csvRejectsUnrepresentableSeries() throws {
        for type in [HealthTypeCatalog.electrocardiogramIdentifier, HealthTypeCatalog.heartbeatSeriesIdentifier] {
            var r = request(); r.metrics = [.init(type: type)]
            #expect(throws: (any Error).self) { try r.validate(now: now) }
            r.format = .jsonl
            try r.validate(now: now)
        }
    }
    @Test func validatesDestinationsWithoutHiddenCredentials() throws {
        for text in ["http://example.org/upload", "https://user:pass@example.org/", "https://example.org/?token=secret", "https://example.org/#other", "file:///tmp/data"] {
            #expect(throws: (any Error).self) { try DataRequest.validateDestination(URL(string: text)!) }
        }
        try DataRequest.validateDestination(URL(string: "https://uploads.example.org/requests")!)
    }
    @Test func answeringLeavesOutOnlyWhatWasDeclined() throws {
        let r = request()
        let answer = r.answered(without: ["HKCategoryTypeIdentifierSleepAnalysis"])
        #expect(answer.metrics == [.init(type: "HKQuantityTypeIdentifierStepCount", function: .sum)])
        #expect(answer.selection().types.isEmpty)
        #expect(answer.id == r.id && answer.startDay == r.startDay)
        #expect(r.answered(without: []) == r)
    }
    @Test func reviewNamesTheServerAndAsksForAgreementOnlyWhenOneReceives() {
        var r = request()
        #expect(r.destinationHost == nil)
        #expect(r.agreement == nil)
        r.destination = .init(name: "A trusted clinic", url: URL(string: "https://uploads.example.org/requests")!)
        #expect(r.destinationHost == "uploads.example.org")
        #expect(r.agreement?.contains("agree to share this with whoever runs this server") == true)
        #expect(r.agreement?.contains("A trusted clinic") == false)
    }
    @Test func privacyNotesSayWhatTheFileHolds() {
        let utc = TimeZone(secondsFromGMT: 0)!
        var r = request()
        var notes = r.privacyNotes(now: now, timeZone: utc)
        #expect(notes.first?.contains("study@example.org") == true)
        #expect(notes.contains { $0.contains("name you gave your Apple Watch") })
        #expect(notes.contains { $0.contains("once you’ve shared it") })
        #expect(!notes.contains { $0.contains("today’s are left out") })
        r.metrics = [.init(type: "HKQuantityTypeIdentifierStepCount", function: .sum)]
        r.endDay = DataRequest.day(now, timeZone: utc)
        r.destination = .init(name: "Team", url: URL(string: "https://example.org/upload")!)
        notes = r.privacyNotes(now: now, timeZone: utc)
        #expect(!notes.contains { $0.contains("Apple Watch") })
        #expect(notes.contains { $0.contains("today’s are left out") })
        #expect(notes.contains { $0.contains("straight from this iPhone to https://example.org/upload") })
    }
    @Test func titleFitsWhateverTheRequesterIsCalled() throws {
        #expect(DataRequest.title(from: "Example team") == "Request from Example team")
        let long = String(repeating: "a", count: 80)
        #expect(DataRequest.title(from: long) == long)
        var r = request()
        r.requester = long; r.title = DataRequest.title(from: long)
        try r.validate(now: now)
    }
    /// Released versions refuse an empty field, so what was left out is said in
    /// words they show as they are.
    @Test func whatWasLeftOutIsSaidInWordsEveryVersionOpens() throws {
        var r = request()
        r.requester = DataRequest.noName; r.title = DataRequest.title(from: r.requester)
        r.purpose = DataRequest.notGiven; r.contact = DataRequest.notGiven
        let parsed = try DataRequest.parse(r.link(now: now).absoluteString, now: now)
        #expect(parsed.title == "Request for health data")
        #expect(DataRequest.given(parsed.requester) == nil)
        #expect(DataRequest.given(parsed.purpose) == nil)
        #expect(DataRequest.given("Example team") == "Example team")
        let note = try #require(parsed.privacyNotes(now: now).first)
        #expect(note == "Whoever wrote this request gave no name. PulsHealth hasn’t checked who they are. They gave no way to reach them.")
        r.contact = ""
        #expect(throws: (any Error).self) { try r.link(now: now) }
    }
    @Test func onlyATitleOfItsOwnIsShown() {
        #expect(DataRequest.ownTitle("Request from Example team", requester: "Example team") == nil)
        #expect(DataRequest.ownTitle("Request for health data", requester: DataRequest.noName) == nil)
        #expect(DataRequest.ownTitle("Sleep and steps", requester: "Example team") == "Sleep and steps")
    }
    @Test func receiptMustMatchBytesAndSubmission() throws {
        let id = UUID(), url = URL(string: "https://example.org/upload")!
        let response = HTTPURLResponse(url: url, statusCode: 201, httpVersion: nil, headerFields: nil)!
        let valid = Data("{\"submissionID\":\"\(id)\",\"sha256\":\"abc\",\"receipt\":\"received\"}".utf8)
        #expect(try RequestUploader.validateReceipt(valid, response: response, submissionID: id, hash: "abc").receipt == "received")
        #expect(throws: (any Error).self) { try RequestUploader.validateReceipt(valid, response: response, submissionID: UUID(), hash: "abc") }
        #expect(throws: (any Error).self) { try RequestUploader.validateReceipt(valid, response: response, submissionID: id, hash: "other") }
        let redirect = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: nil)!
        #expect(throws: (any Error).self) { try RequestUploader.validateReceipt(valid, response: redirect, submissionID: id, hash: "abc") }
    }
}

private final class RequestUploadStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if request.url!.path == "/oversized" {
            client?.urlProtocol(self, didLoad: Data(repeating: 65, count: 20_000))
        } else {
            let body: [String: String] = ["submissionID": request.value(forHTTPHeaderField: "Idempotency-Key") ?? "",
                "sha256": request.value(forHTTPHeaderField: "X-Puls-SHA256") ?? "", "receipt": "received"]
            client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: body))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

struct RequestUploadIntegrationTests {
    @Test func postsArchiveAndValidatesReceiverReceipt() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("test ZIP bytes".utf8).write(to: file); defer { try? FileManager.default.removeItem(at: file) }
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [RequestUploadStub.self]
        var r = DataRequest(title: "Test", requester: "Team", purpose: "Test delivery", contact: "test@example.org",
            startDay: "2026-01-01", endDay: "2026-01-02", metrics: [.init(type: "HKQuantityTypeIdentifierHeartRate")],
            destination: .init(name: "Team", url: URL(string: "https://example.org/upload")!))
        let id = UUID()
        let receipt = try await RequestUploader().upload(file: file, request: r, submissionID: id, configuration: config)
        #expect(receipt.submissionID == id)
        #expect(receipt.sha256 == (try RequestUploader.digest(file)))
        let retry = try await RequestUploader().upload(file: file, request: r, submissionID: id, configuration: config)
        #expect(receipt == retry)
        r.destination?.url = URL(string: "https://example.org/oversized")!
        await #expect(throws: (any Error).self) {
            try await RequestUploader().upload(file: file, request: r, submissionID: id, configuration: config)
        }
    }
}

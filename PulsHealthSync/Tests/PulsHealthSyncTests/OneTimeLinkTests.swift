import Foundation
import Testing
@testable import PulsHealthSync

private let user = "5ea4d000-0000-4000-8000-000000000001"
private let steps = "HKQuantityTypeIdentifierStepCount"
private let weight = "HKQuantityTypeIdentifierBodyMass"
private let workouts = HealthTypeCatalog.workoutIdentifier
private let items = "url=https%3A%2F%2Fsync.example.test&token=s3cr3t-t0ken&user=\(user)"

private func calendar(_ zone: String = "America/New_York") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

private func midnight(_ year: Int, _ month: Int, _ day: Int, in calendar: Calendar) -> Date {
    calendar.startOfDay(for: calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!)
}

private func link(_ rest: String) throws -> OneTimeLink {
    try OneTimeLink.parse("puls://once?\(items)&\(rest)").get()
}

/// A one-time link and a setup link carry the same items. What keeps one copy
/// from becoming an ongoing sync is that neither is ever read as the other.
@Suite struct OneTimeLinkTests {
    @Test func readsTheServerTheDataAndTheDates() throws {
        let link = try link("types=\(weight),\(workouts)&daily=\(steps)&workouts=routes&from=2026-11-22&to=2026-12-21")
        #expect(link.payload.serverURL.absoluteString == "https://sync.example.test")
        #expect(link.payload.token == "s3cr3t-t0ken")
        #expect(link.payload.userID == user)
        #expect(link.selection.rawTypes == [weight, workouts])
        #expect(link.selection.dailyTypes == [steps])
        #expect(link.selection.includesRoutes)
        #expect(!link.selection.includesEnhancedWorkouts)
        #expect(link.firstDay == "2026-11-22")
        #expect(link.lastDay == "2026-12-21")
    }

    @Test func readsThePageThatCarriesItAndAPasteAroundIt() throws {
        let direct = try link("types=\(weight)")
        for text in [
            "https://pulshealth.com/once/#\(items)&types=\(weight)",
            "https://pulshealth.com/once#\(items)&types=\(weight)",
            "Open this: <puls://once?\(items)&types=\(weight)>",
        ] {
            #expect(try OneTimeLink.parse(text).get() == direct)
        }
    }

    @Test func neitherKindIsEverReadAsTheOther() {
        for text in ["puls://once?\(items)&types=\(weight)", "https://pulshealth.com/once/#\(items)&types=\(weight)"] {
            #expect(PairingPayload.parse(text) == .failure(.oneTimeLink))
        }
        for text in [
            "puls://pair?\(items)&types=\(weight)&once=1&from=2026-11-22",
            "https://pulshealth.com/setup/#\(items)&types=\(weight)",
            "https://pulshealth.com.example.test/once/#\(items)&types=\(weight)",
            "http://pulshealth.com/once/#\(items)&types=\(weight)",
            "puls://request?data=x", "hello", "",
        ] {
            #expect(!OneTimeLink.recognizes(text))
            #expect(OneTimeLink.parse(text) == .failure(.notAOneTimeLink))
        }
    }

    @Test(arguments: [
        "", "types=", "types=\(weight)&from=yesterday", "types=\(weight)&from=2026-02-30",
        "types=\(weight)&from=22-11-2026", "types=\(weight)&to=2026-1-2",
        "types=\(weight)&from=2026-12-02&to=2026-12-01", "types=\(weight)&from=",
    ])
    func aBrokenLinkIsRefusedWhole(_ rest: String) {
        #expect(OneTimeLink.parse("puls://once?\(items)&\(rest)") == .failure(.incomplete))
    }

    @Test func aFailureNeverRepeatsTheToken() {
        let results = [
            OneTimeLink.parse("puls://once?url=ftp://x&token=s3cr3t-t0ken&user=\(user)&types=\(weight)"),
            OneTimeLink.parse("puls://once?url=https://x.example&token=s3cr3t-t0ken&user=nobody&types=\(weight)"),
        ]
        for case .failure(let failure) in results {
            #expect(!failure.localizedDescription.contains("s3cr3t"))
        }
        #expect(results[1] == .failure(.incomplete))
    }

    // MARK: - Dates

    @Test func datesAreWholeLocalDaysAndBothAreIncluded() throws {
        let link = try link("types=\(weight)&from=2026-11-22&to=2026-12-01")
        for zone in ["America/New_York", "Asia/Tokyo", "UTC"] {
            let calendar = calendar(zone)
            let now = midnight(2026, 12, 22, in: calendar).addingTimeInterval(36_000)
            #expect(link.dates(now: now, calendar: calendar)
                == midnight(2026, 11, 22, in: calendar)..<midnight(2026, 12, 2, in: calendar))
        }
    }

    @Test func withoutDatesItIsTheThirtyDaysBeforeToday() throws {
        let calendar = calendar()
        let now = midnight(2026, 12, 22, in: calendar).addingTimeInterval(36_000)
        #expect(try link("types=\(weight)").dates(now: now, calendar: calendar)
            == midnight(2026, 11, 22, in: calendar)..<midnight(2026, 12, 22, in: calendar))
        #expect(try link("types=\(weight)&to=2026-10-31").dates(now: now, calendar: calendar)
            == midnight(2026, 10, 2, in: calendar)..<midnight(2026, 11, 1, in: calendar))
    }

    @Test func aDayThatIsNotOverIsNotSent() throws {
        let calendar = calendar()
        let now = midnight(2026, 12, 22, in: calendar).addingTimeInterval(36_000)
        let today = midnight(2026, 12, 22, in: calendar)
        #expect(try link("types=\(weight)&from=2026-12-20&to=2027-01-31").dates(now: now, calendar: calendar)?.upperBound == today)
        #expect(try link("types=\(weight)&from=2026-12-22").dates(now: now, calendar: calendar) == nil)
    }
}

@Suite struct OneTimeReviewTests {
    private let zone = calendar()
    private var now: Date { midnight(2026, 12, 22, in: zone).addingTimeInterval(36_000) }

    private func review(_ rest: String, lastSent: Date? = nil) throws -> OneTimeReview {
        try #require(OneTimeReview(link: try link(rest), lastSent: lastSent, now: now, calendar: zone))
    }

    @Test func theFreePlanSendsTheLastThirtyDays() throws {
        let review = try review("types=\(weight)&from=2025-01-01")
        #expect(review.dates(.unrestricted)?.lowerBound == midnight(2025, 1, 1, in: zone))
        #expect(review.datesProblem(.unrestricted) == nil)
        #expect(!review.isShortened(.unrestricted))

        let free = try #require(review.dates(.free))
        #expect(free.lowerBound == midnight(2026, 11, 22, in: zone))
        #expect(review.lastDay(of: free) == midnight(2026, 12, 21, in: zone))
        #expect(review.isShortened(.free))
        #expect(review.datesProblem(.free) == nil, "the dates and the plan say it")
        #expect(review.canContinue(.free))
    }

    @Test func aLinkWithoutDatesFitsTheFreePlanExactly() throws {
        let review = try review("types=\(weight)")
        #expect(!review.isShortened(.free))
        #expect(review.datesProblem(.free) == nil)
    }

    @Test func whollyOlderDatesNeedPro() throws {
        let review = try review("types=\(weight)&from=2025-01-01&to=2025-02-01")
        #expect(!review.canContinue(.free))
        #expect(review.isShortened(.free))
        #expect(review.datesProblem(.free) != nil)
        #expect(review.canContinue(.unrestricted))
    }

    @Test func datesStillAheadCannotContinueOnAnyPlan() throws {
        let review = try review("types=\(weight)&from=2027-01-01&to=2027-01-31")
        #expect(!review.canContinue(.unrestricted))
        #expect(!review.isShortened(.free))
        #expect(review.datesProblem(.unrestricted) != nil)
    }

    /// Export's rule, not sync's: five types is a limit on what stays connected.
    @Test func anyNumberOfTypesFitsTheFreePlan() throws {
        let types = HealthTypeCatalog.all.prefix(8).map(\.identifier).joined(separator: ",")
        #expect(try review("types=\(types)").canContinue(.free))
    }

    @Test func declinedTypesAreLeftOutAndNothingLeftCannotContinue() throws {
        var review = try review("types=\(weight)&daily=\(steps)")
        review.request.set(weight, included: false)
        #expect(review.request.selection.typeIdentifiers == [steps])
        review.request.set(steps, included: false)
        #expect(!review.canContinue(.unrestricted))
    }

    @Test func itNeverSpeaksOfReplacingADatabase() throws {
        #expect(try review("types=\(weight)").notices.isEmpty)
        let again = try review("types=\(weight)", lastSent: now)
        #expect(again.notices.count == 1)
        #expect(again.privacyNotes.contains { $0.hasPrefix("Your name, email") })
        #expect(!again.privacyNotes.contains { $0.contains("To stop") }, "one copy ends by itself")
        #expect(!OneTimeReview.agreement.contains("stop"))
    }
}

@Suite struct OneTimeSenderTests {
    private actor Server: SyncTransport {
        private(set) var batches: [SyncBatch] = []
        var error: (any Error)?
        func fail(_ error: (any Error)?) { self.error = error }
        func upload(_ batch: SyncBatch) async throws -> UploadResult {
            batches.append(batch)
            if let error { throw error }
            return UploadResult(bytesSent: 1, duration: 0)
        }
    }

    private func sample(_ type: String) -> SyncSample {
        SyncSample(uuid: UUID(), type: type, kind: .quantity, start: Date(), end: Date(), value: 1, unit: "kg")
    }

    private func batch(
        samples: [SyncSample] = [], deletions: [SyncDeletion] = [], aggregates: [AggregateSampleRow] = []
    ) -> SyncBatch {
        SyncBatch(
            deviceID: "d", type: weight, reason: .manual, samples: samples, deletions: deletions,
            aggregates: aggregates, profile: ProfilePayload(name: "Test Person"))
    }

    private func day(_ offset: Double, value: Double?) -> AggregateSampleRow {
        let start = Date(timeIntervalSince1970: offset * 86_400)
        return AggregateSampleRow(
            type: steps, function: .sum, intervalValue: 1, intervalUnit: .day, deviceFilter: .all,
            bucketStart: start, bucketEnd: start.addingTimeInterval(86_400), value: value)
    }

    /// Only the chosen data leaves: no profile, and nothing about samples that
    /// were deleted from Health.
    @Test func sendsTheDataAndNothingAboutThePerson() async throws {
        let server = Server()
        let transport = OneTimeTransport(server)
        let deletion = SyncDeletion(uuid: UUID(), type: weight)
        _ = try await transport.upload(batch(deletions: [deletion]))
        #expect(await server.batches.isEmpty)
        _ = try await transport.upload(batch(samples: [sample(weight)], deletions: [deletion]))
        let sent = try #require(await server.batches.first)
        #expect(sent.deletions.isEmpty)
        #expect(sent.profile == nil)
        #expect(sent.samples.count == 1)
    }

    /// A resumed run computes days again: they count once. Empty days do not.
    @Test func countsWhatWasAcknowledgedOnce() async throws {
        let transport = OneTimeTransport(Server())
        _ = try await transport.upload(batch(samples: [sample(weight), sample(weight)]))
        _ = try await transport.upload(batch(aggregates: [day(1, value: 5), day(2, value: nil)]))
        _ = try await transport.upload(batch(aggregates: [day(1, value: 5), day(3, value: 6)]))
        #expect(await transport.counts == [weight: .init(records: 2), steps: .init(days: 2)])
    }

    /// One dead upload ends the run; the next run starts clean.
    @Test func aFailedUploadStopsTheOthersUntilTheNextTry() async throws {
        let server = Server()
        let transport = OneTimeTransport(server)
        await server.fail(TransportError.serverError(status: 401, body: ""))
        for _ in 0..<3 {
            await #expect(throws: TransportError.self) { try await transport.upload(batch(samples: [sample(weight)])) }
        }
        #expect(await server.batches.count == 1)
        #expect(await transport.failure != nil)
        #expect(await transport.counts.isEmpty)

        await server.fail(nil)
        await transport.begin(progress: nil)
        _ = try await transport.upload(batch(samples: [sample(weight)]))
        #expect(await transport.counts[weight]?.records == 1)
    }

    @Test func theEngineGetsTheSelectionTheDatesAndNoServer() throws {
        let link = try link("types=\(weight),\(workouts)&daily=\(steps)&workouts=enhanced")
        let dates = Date(timeIntervalSince1970: 1_000_000)..<Date(timeIntervalSince1970: 2_000_000)
        let config = ExportPlan.configuration(
            for: OneTimeSender.exportRequest(server: link.payload, selection: link.selection, dates: dates))
        #expect(config.enabledTypes == [weight, workouts])
        #expect(config.aggregates.map(\.typeIdentifier) == [steps])
        #expect(config.aggregates.allSatisfy { $0.settleDelay == 0 && $0.enabled })
        #expect(config.includeWorkoutEnhancedData)
        #expect(!config.includeWorkoutRoutes)
        #expect(config.startDate == dates.lowerBound)
        #expect(config.serverURL == nil)
        #expect(config.authToken == nil)
        #expect(config.userName == nil)
    }

    @Test func nothingIsLeftOnDiskAfterDiscard() async throws {
        let link = try link("types=\(weight)")
        let sender = OneTimeSender(
            to: link.payload, selection: link.selection, dates: Date(timeIntervalSince1970: 0)..<Date())
        let before = try? FileManager.default.contentsOfDirectory(atPath: OneTimeSender.root.path)
        await sender.discard()
        let after = (try? FileManager.default.contentsOfDirectory(atPath: OneTimeSender.root.path)) ?? []
        #expect(after.count < max(before?.count ?? 0, 1))
    }
}

@Suite struct SentCopiesTests {
    @Test func theListSurvivesAndHoldsNoTokenOrReading() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("puls-copies-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let copies = SentCopies(directory: directory)
        #expect(copies.load() == [])
        let copy = SentCopy(
            server: "sync.example.test", userID: user, sentAt: Date(timeIntervalSince1970: 1_800_000_000),
            dates: Date(timeIntervalSince1970: 0)..<Date(timeIntervalSince1970: 86_400),
            types: [weight, steps], isComplete: true)
        try copies.save([copy])
        #expect(SentCopies(directory: directory).load() == [copy])

        let file = directory.appendingPathComponent("sent-copies.json")
        let stored = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])
        #expect(Set(stored[0].keys) == ["id", "server", "userID", "sentAt", "start", "end", "types", "isComplete"])
        #expect(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    /// Unreadable is not empty: saving over it would lose the list.
    @Test func anUnreadableListIsNotAnEmptyOne() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("puls-copies-\(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent("sent-copies.json"), withIntermediateDirectories: true)
        #expect(SentCopies(directory: directory).load() == nil)
    }
}

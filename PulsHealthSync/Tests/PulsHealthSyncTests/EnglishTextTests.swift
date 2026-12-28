import Foundation
import Testing
@testable import PulsHealthSync

/// The English of texts that are put together from a count, a name or a list.
/// The expected ones are what the app said before its texts could be
/// translated, so a change to the catalog or the code that alters them shows.
@Suite struct EnglishTextTests {
    @Test func factsAreJoinedByCommas() {
        #expect(["Running", "today", "31 min"].joinedByCommas == "Running, today, 31 min")
        #expect(["Running"].prefix(3).joinedByCommas == "Running")
    }

    private static let steps = "HKQuantityTypeIdentifierStepCount"
    private static let heartRate = "HKQuantityTypeIdentifierHeartRate"

    // MARK: - Aggregates

    private static let aggregates: [(AggregateFunction, Int, AggregateIntervalUnit, String, String)] = [
        (.sum, 1, .minute, "Total every minute", "one total a minute"),
        (.sum, 2, .minute, "Total every 2 minutes", "one total every 2 minutes"),
        (.sum, 1, .hour, "Hourly total", "one total an hour"),
        (.sum, 2, .hour, "Total every 2 hours", "one total every 2 hours"),
        (.sum, 1, .day, "Daily total", "one total a day"),
        (.sum, 2, .day, "Total every 2 days", "one total every 2 days"),
        (.sum, 1, .week, "Weekly total", "one total a week"),
        (.sum, 2, .week, "Total every 2 weeks", "one total every 2 weeks"),
        (.sum, 1, .month, "Monthly total", "one total a month"),
        (.sum, 2, .month, "Total every 2 months", "one total every 2 months"),
        (.average, 1, .minute, "Average every minute", "one average a minute"),
        (.average, 2, .minute, "Average every 2 minutes", "one average every 2 minutes"),
        (.average, 1, .hour, "Hourly average", "one average an hour"),
        (.average, 2, .hour, "Average every 2 hours", "one average every 2 hours"),
        (.average, 1, .day, "Daily average", "one average a day"),
        (.average, 2, .day, "Average every 2 days", "one average every 2 days"),
        (.average, 1, .week, "Weekly average", "one average a week"),
        (.average, 2, .week, "Average every 2 weeks", "one average every 2 weeks"),
        (.average, 1, .month, "Monthly average", "one average a month"),
        (.average, 2, .month, "Average every 2 months", "one average every 2 months"),
        (.min, 1, .minute, "Minimum every minute", "the lowest of each minute"),
        (.min, 2, .minute, "Minimum every 2 minutes", "the lowest of every 2 minutes"),
        (.min, 1, .hour, "Hourly minimum", "the lowest of each hour"),
        (.min, 2, .hour, "Minimum every 2 hours", "the lowest of every 2 hours"),
        (.min, 1, .day, "Daily minimum", "the lowest of each day"),
        (.min, 2, .day, "Minimum every 2 days", "the lowest of every 2 days"),
        (.min, 1, .week, "Weekly minimum", "the lowest of each week"),
        (.min, 2, .week, "Minimum every 2 weeks", "the lowest of every 2 weeks"),
        (.min, 1, .month, "Monthly minimum", "the lowest of each month"),
        (.min, 2, .month, "Minimum every 2 months", "the lowest of every 2 months"),
        (.max, 1, .minute, "Maximum every minute", "the highest of each minute"),
        (.max, 2, .minute, "Maximum every 2 minutes", "the highest of every 2 minutes"),
        (.max, 1, .hour, "Hourly maximum", "the highest of each hour"),
        (.max, 2, .hour, "Maximum every 2 hours", "the highest of every 2 hours"),
        (.max, 1, .day, "Daily maximum", "the highest of each day"),
        (.max, 2, .day, "Maximum every 2 days", "the highest of every 2 days"),
        (.max, 1, .week, "Weekly maximum", "the highest of each week"),
        (.max, 2, .week, "Maximum every 2 weeks", "the highest of every 2 weeks"),
        (.max, 1, .month, "Monthly maximum", "the highest of each month"),
        (.max, 2, .month, "Maximum every 2 months", "the highest of every 2 months"),
        (.mostRecent, 1, .minute, "Latest each minute", "the latest of each minute"),
        (.mostRecent, 2, .minute, "Latest every 2 minutes", "the latest of every 2 minutes"),
        (.mostRecent, 1, .hour, "Latest each hour", "the latest of each hour"),
        (.mostRecent, 2, .hour, "Latest every 2 hours", "the latest of every 2 hours"),
        (.mostRecent, 1, .day, "Latest each day", "the latest of each day"),
        (.mostRecent, 2, .day, "Latest every 2 days", "the latest of every 2 days"),
        (.mostRecent, 1, .week, "Latest each week", "the latest of each week"),
        (.mostRecent, 2, .week, "Latest every 2 weeks", "the latest of every 2 weeks"),
        (.mostRecent, 1, .month, "Latest each month", "the latest of each month"),
        (.mostRecent, 2, .month, "Latest every 2 months", "the latest of every 2 months"),
        (.duration, 1, .minute, "Duration every minute", "time covered each minute"),
        (.duration, 2, .minute, "Duration every 2 minutes", "time covered every 2 minutes"),
        (.duration, 1, .hour, "Hourly duration", "time covered each hour"),
        (.duration, 2, .hour, "Duration every 2 hours", "time covered every 2 hours"),
        (.duration, 1, .day, "Daily duration", "time covered each day"),
        (.duration, 2, .day, "Duration every 2 days", "time covered every 2 days"),
        (.duration, 1, .week, "Weekly duration", "time covered each week"),
        (.duration, 2, .week, "Duration every 2 weeks", "time covered every 2 weeks"),
        (.duration, 1, .month, "Monthly duration", "time covered each month"),
        (.duration, 2, .month, "Duration every 2 months", "time covered every 2 months"),
    ]

    @Test func everyAggregateIsNamedAsBefore() {
        #expect(Self.aggregates.count == AggregateFunction.allCases.count * AggregateIntervalUnit.allCases.count * 2)
        for (function, value, unit, label, amount) in Self.aggregates {
            func config(_ devices: AggregateDeviceFilter) -> AggregateConfig {
                AggregateConfig(
                    typeIdentifier: Self.heartRate, function: function, intervalValue: value,
                    intervalUnit: unit, deviceFilter: devices)
            }
            #expect(config(.all).label == label)
            #expect(config(.watch).label == label + " · Apple Watch")
            #expect(config(.iphone).label == label + " · iPhone")
            #expect(config(.all).amount == amount)
            #expect(config(.watch).amount == amount + " from Apple Watch")
            #expect(config(.iphone).amount == amount + " from iPhone")
            for devices in AggregateDeviceFilter.allCases {
                #expect(config(devices).logLabel == config(devices).label)
                #expect(config(devices).localizedSummaryLabel == config(devices).summaryLabel)
            }
        }
    }

    @Test func intervalsAndSummaryLabels() {
        func config(_ value: Int, _ unit: AggregateIntervalUnit) -> AggregateConfig {
            AggregateConfig(
                typeIdentifier: Self.heartRate, function: .mostRecent, intervalValue: value,
                intervalUnit: unit, deviceFilter: .watch)
        }
        #expect(AggregateIntervalUnit.allCases.map { config(1, $0).intervalLabel }
            == ["1 minute", "1 hour", "1 day", "1 week", "1 month"])
        #expect(AggregateIntervalUnit.allCases.map { config(2, $0).intervalLabel }
            == ["2 minutes", "2 hours", "2 days", "2 weeks", "2 months"])
        #expect(config(1, .hour).summaryLabel == "Most Recent · 1 hour · Apple Watch")
        #expect(config(5, .minute).summaryLabel == "Most Recent · 5 minutes · Apple Watch")
        #expect(AggregateFunction.allCases.map(\.displayName)
            == ["Sum", "Average", "Minimum", "Maximum", "Most Recent", "Duration"])
        #expect(AggregateFunction.allCases.map(\.plainName)
            == ["Total", "Average", "Minimum", "Maximum", "Latest", "Duration"])
        #expect(AggregateIntervalUnit.allCases.map(\.displayName) == ["Minute", "Hour", "Day", "Week", "Month"])
        #expect(AggregateIntervalUnit.allCases.map(\.adjective) == [nil, "Hourly", "Daily", "Weekly", "Monthly"])
        #expect(AggregateDeviceFilter.allCases.map(\.displayName) == ["All Devices", "Apple Watch", "iPhone"])
        #expect(AggregateDeviceFilter.allCases.map(\.choiceName)
            == ["All Devices", "Apple Watch Only", "iPhone Only"])
    }

    @Test func amountsJoinIntoOneSentence() {
        #expect(SetupSelection.sentence([]) == "")
        #expect(SetupSelection.sentence(["every reading"]) == "Every reading")
        #expect(SetupSelection.sentence(["every reading", "one total a day"]) == "Every reading, and one total a day")
        #expect(SetupSelection.sentence(["every reading", "one total a day", "the highest of each hour"])
            == "Every reading, one total a day, and the highest of each hour")
        let workouts = HealthTypeCatalog.workoutIdentifier
        #expect(SetupSelection(rawTypes: [workouts]).detail(for: workouts)
            == "Each workout’s type, time, distance and energy")
        #expect(SetupSelection(rawTypes: [workouts], includesEnhancedWorkouts: true).detail(for: workouts)
            == "Each workout, with heart rate, pace and splits")
    }

    // MARK: - Counts

    @Test func reconciliationSummaries() {
        var report = ReconciliationReport(type: Self.steps)
        for windows in [1, 2] {
            report.windowsChecked = windows
            #expect(report.localizedSummary == (windows == 1 ? "1 month matches" : "\(windows) months match"))
            #expect(report.localizedSummary == report.summary)
        }
        for count in [1, 2] {
            report.windowsMismatched = count
            report.samplesReuploaded = count
            report.orphanDeletionsSent = count
            report.windowsUnverified = count
            report.orphanDeletionsWithheld = count
            #expect(report.localizedSummary == report.summary)
        }
        #expect(report.localizedSummary
            == "2/2 windows repaired: +2 samples, 2 removed from server; 2 windows left alone: Health returned nothing where the server has 2 rows")
        report.readableSince = Date(timeIntervalSince1970: 1_790_000_000)
        #expect(report.localizedSummary == report.summary)
    }

    @Test func planLimits() throws {
        func link(_ types: [String]) throws -> SetupLinkReview {
            try #require(SetupLinkReview(payload: PairingPayload(
                serverURL: URL(string: "https://puls.example.com")!, token: "t", userID: UUID().uuidString,
                selection: SetupSelection(rawTypes: Set(types), unavailableCount: types.count)), connections: []))
        }
        #expect(try link([Self.steps]).notices
            == ["One item in this link can’t be sent from this iPhone and is left out."])
        #expect(try link([Self.steps, Self.heartRate]).notices
            == ["2 items in this link can’t be sent from this iPhone and are left out."])
        #expect(try link([Self.steps]).title == "Send your data to this server?")
        #expect(SetupLinkReview.agreement
            == "By tapping Continue, you agree to share this with whoever runs this server, who is responsible for your data.")
        #expect(SetupLinkReview.agreement(with: "Ada")
            == "By tapping Continue, you agree to share this with Ada, who is responsible for your data.")
        #expect(SetupLinkReview.agreement(with: "Acme", "which")
            == "By tapping Continue, you agree to share this with Acme, which is responsible for your data.")
    }

    @Test func requestAuthors() {
        #expect(DataRequest.authorNote(name: "Ada", contact: "ada@example.com")
            == "Ada wrote this request. PulsHealth hasn’t checked who they are. Contact: ada@example.com")
        #expect(DataRequest.authorNote(name: DataRequest.noName, contact: DataRequest.notGiven)
            == "Whoever wrote this request gave no name. PulsHealth hasn’t checked who they are. They gave no way to reach them.")
    }

    @Test func skippedSamples() {
        var outcome = SampleCursor.Outcome()
        let instant = SampleCursor.SkippedInstant(instant: Date(timeIntervalSince1970: 0), seen: 20_000)
        let one = "1970-01-01T00:00:00Z (20000 read)"
        outcome.skippedInstants = [instant]
        #expect(outcome.skipNote
            == "Skipped readings at 1 point in time, because more than 20000 start at once: \(one)")
        outcome.skippedInstants = Array(repeating: instant, count: 5)
        #expect(outcome.skipNote
            == "Skipped readings at 5 points in time, because more than 20000 start at once: \(one), \(one), \(one) and 2 more")
    }

    // MARK: - Failures

    @Test func connectionFailuresWithAndWithoutAHost() {
        func text(_ code: URLError.Code, _ host: String?) -> String {
            ConnectionTester.describe(URLError(
                code, userInfo: host.map { [NSURLErrorFailingURLErrorKey: URL(string: "https://\($0)/v1")!] } ?? [:]))
        }
        for (host, name) in [("h.example.com", "h.example.com"), (nil, "the server")] as [(String?, String)] {
            #expect(text(.appTransportSecurityRequiresSecureConnection, host)
                == "iOS blocks plain http:// to \(name). Use https://, or a local-network host.")
            #expect(text(.secureConnectionFailed, host).hasPrefix("TLS handshake with \(name) failed ("))
            #expect(text(.cannotFindHost, host) == "DNS could not resolve \(name).")
            #expect(text(.timedOut, host) == "Timed out waiting for \(name).")
            #expect(text(.cannotConnectToHost, host)
                == "\(name) refused the connection (is it running on that port?).")
            #expect(text(.badServerResponse, host) == "\(name) sent a response that is not HTTP.")
        }
        #expect(ConnectionTestResult.unsupportedProtocol(supportedVersions: []).message
            == "This server does not support this app version (it speaks protocol none; this app speaks \(PulsProtocol.version)).")
        #expect(ConnectionTestResult.unsupportedProtocol(supportedVersions: [2, 3]).message
            == "This server does not support this app version (it speaks protocol 2, 3; this app speaks \(PulsProtocol.version)).")
    }

    @Test func failuresNameTheTypeAndKeepAServersOwnWords() {
        let unknown = SyncError.readableHistoryUnknown(Self.steps)
        #expect(unknown.localizedDescription
            == "Could not tell how much Steps history iOS lets PulsHealth read, so nothing that could overwrite or delete server data was sent for it.")
        #expect(unknown.logDescription == unknown.localizedDescription)
        for words in ["Only 5% left, %@ and %lld", "", "Connected."] {
            #expect(MemberClient.Failure.refused(status: 409, code: "x", message: words).localizedDescription == words)
            #expect(DataRequest.Invalid(words).message == words)
        }
        #expect(HealthExportError.failed([]).localizedDescription == "Nothing could be exported")
        #expect(HealthExportError.failed([ExportIssue(message: "boom")]).localizedDescription
            == "Nothing could be exported: boom")
        #expect(ServerIdentityChange(
            from: ServerIdentity(url: URL(string: "https://a.example.com")!, userID: "1")!,
            to: ServerIdentity(url: URL(string: "https://b.example.com")!, userID: "2")!).summary
            == "server a.example.com → b.example.com; user ID 1 → 2")
    }

    // MARK: - What stays English

    @Test func theManifestTakesTheEnglishMessage() throws {
        let issue = ExportIssue(type: Self.steps, message: "Nicht gelesen", english: "Not read")
        let data = try JSONEncoder().encode(issue)
        #expect(try JSONDecoder().decode([String: String].self, from: data) == ["type": Self.steps, "message": "Not read"])
        #expect(try JSONDecoder().decode(ExportIssue.self, from: data) == ExportIssue(type: Self.steps, message: "Not read"))
    }

    @Test func aSavedErrorIsShownAsItWasAndQuotedInEnglish() throws {
        let heartRate = AggregateConfig(typeIdentifier: Self.heartRate, function: .average, intervalUnit: .hour)
        var configuration = SyncConfiguration()
        configuration.enabledTypes = [Self.steps]
        configuration.aggregates = [heartRate]
        var type = TypeSyncState(identifier: Self.steps)
        type.lastError = "Kein Zugriff"
        type.lastErrorInEnglish = "No access"
        var series = AggregateSyncState(configID: heartRate.id)
        series.lastError = "Kein Zugriff"
        series.lastErrorInEnglish = "No access"
        let issues = ExportPlan.failures(
            config: configuration,
            outcome: .init(typeStates: [Self.steps: type], aggregateStates: [heartRate.id: series]), events: [])
        #expect(issues.map(\.message) == ["Kein Zugriff", "Aggregate Average · 1 hour: Kein Zugriff"])
        #expect(issues.map(\.englishMessage) == ["No access", "Aggregate Average · 1 hour: No access"])
        #expect(ExportPlan.failures(config: configuration, outcome: .init(), events: []).map(\.message)
            == ["This type was not read to the end", "Aggregate Average · 1 hour: not computed to the end"])
    }
}

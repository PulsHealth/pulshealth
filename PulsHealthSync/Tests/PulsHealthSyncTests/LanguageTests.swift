import Foundation
import Testing
@testable import PulsHealthSync

/// Files, headers and everything sent stay as they are whatever the phone's
/// language is. Run once more under another language and region:
///
///     scripts/test-ios.py --suite package --language de --only-testing PulsHealthSyncTests/ExportLanguageTests
///
/// Both runs compare with the same file, `Fixtures/export-files.txt`, so the
/// two exports are the same byte for byte. After a wanted change of the files,
/// write it anew with TEST_RUNNER_PULS_WRITE_EXPORT_FIXTURE=1.
@Suite struct ExportLanguageTests {
    private static let fixture = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().appendingPathComponent("Fixtures/export-files.txt")

    private static let heartRate = "HKQuantityTypeIdentifierHeartRate"
    private static let sleep = "HKCategoryTypeIdentifierSleepAnalysis"
    private static let workoutID = UUID(uuidString: "AAAAAAAA-0000-4000-8000-000000000001")!

    private static func id(_ n: Int) -> UUID {
        UUID(uuidString: "00000000-0000-4000-8000-" + String(repeating: "0", count: 11) + "\(n)")!
    }
    private static func date(_ seconds: Double) -> Date { Date(timeIntervalSince1970: 1_750_000_000 + seconds) }

    private static func batches() -> [SyncBatch] {
        var reading = SyncSample(uuid: id(1), type: heartRate, kind: .quantity, start: date(0.25), end: date(1.5),
                                 value: 12_345.678, unit: "count/min", sourceName: "Grüße, \"Uhr\"",
                                 metadata: ["note": .string("a;b"), "number": .number(1_234.5)])
        reading.sourceBundleID = "org.example.writer"; reading.sourceVersion = "2.1"; reading.device = "Watch"
        let night = SyncSample(uuid: id(2), type: sleep, kind: .category, start: date(-30_000), end: date(0),
                               category: 3, sourceName: "Apple Watch")
        let workout = SyncSample(
            uuid: workoutID, type: HealthTypeCatalog.workoutIdentifier, kind: .workout, start: date(0), end: date(1_800),
            sourceName: "Apple Watch",
            workout: WorkoutDetail(activityType: "running", duration: 1_800.5, totalEnergyKcal: 1_312.25,
                                   totalDistanceMeters: 5_012.5))
        let ecg = SyncSample(uuid: id(3), type: HealthTypeCatalog.electrocardiogramIdentifier, kind: .ecg,
                             start: date(0), end: date(30),
                             ecg: ECGDetail(classification: "sinusRhythm", symptomsStatus: "none", voltagesUV: [1.5, -2, 3]))
        let day = AggregateFunction.allCases.map { function in
            AggregateSampleRow(type: heartRate, function: function, intervalValue: 1, intervalUnit: .day,
                               deviceFilter: function == .average ? .watch : .all,
                               bucketStart: date(-50_000), bucketEnd: date(36_400), value: 1_061.5, unit: "count/min")
        }
        func batch(_ type: String, samples: [SyncSample] = [], routes: [RoutePayload] = [],
                   series: [WorkoutSeriesPayload] = [], aggregates: [AggregateSampleRow] = [],
                   rings: [ActivitySummaryRow] = []) -> SyncBatch {
            SyncBatch(batchID: id(9), deviceID: "device", type: type, reason: .manual, samples: samples, deletions: [],
                      routes: routes, series: series, aggregates: aggregates, activitySummaries: rings,
                      exportedAt: date(0))
        }
        return [
            batch(heartRate, samples: [reading]),
            batch(sleep, samples: [night]),
            batch(HealthTypeCatalog.workoutIdentifier, samples: [workout],
                  routes: [RoutePayload(workoutUUID: workoutID, points: [RoutePoint(t: date(1), lat: 1.25, lon: -2.5)])],
                  series: [WorkoutSeriesPayload(workoutUUID: workoutID, type: heartRate, unit: "count/min",
                                                points: [SeriesPoint(t: date(1), value: 1_120.5)])]),
            batch(HealthTypeCatalog.electrocardiogramIdentifier, samples: [ecg]),
            batch(heartRate, aggregates: day),
            batch(HealthTypeCatalog.activitySummaryIdentifier,
                  rings: [ActivitySummaryRow(date: date(-50_000), localDate: "2025-06-15", moveKcal: 1_412.5)]),
        ]
    }

    /// JSON has its keys in another order in every run, and names the zone and
    /// the app version it was made with. One object per line, in both formats.
    private static func sorted(_ text: String) throws -> String {
        try text.split(separator: "\n").map { line in
            let isListed = line.hasSuffix(",")
            guard var object = try? JSONSerialization.jsonObject(
                with: Data((isListed ? line.dropLast() : line).utf8)) as? [String: Any] else { return String(line) }
            for key in ["clientVersion", "timeZoneID"] where object[key] != nil { object[key] = "test" }
            let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
            return String(decoding: data, as: UTF8.self) + (isListed ? "," : "")
        }.joined(separator: "\n")
    }

    /// Every file of an export in every format, layout and kind of date.
    private static func everyFile() throws -> String {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("language-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        var parts: [String] = []
        func write(_ name: String, _ writer: (URL) -> any ExportWriter) throws {
            let folder = directory.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let writer = writer(folder)
            for batch in batches() { _ = try writer.write(batch) }
            for file in try writer.finish().sorted(by: { $0.url.lastPathComponent < $1.url.lastPathComponent }) {
                let text = try String(contentsOf: file.url, encoding: .utf8)
                parts.append("=== \(name)/\(file.url.lastPathComponent)\n"
                    + (file.url.pathExtension == "csv" ? text : try sorted(text)))
            }
        }
        for layout in ExportCSVLayout.allCases {
            for format in ExportCSVDateFormat.allCases {
                for readable in [false, true] {
                    var options = ExportCSVOptions()
                    options.layout = layout; options.dateFormat = format; options.readableTypeNames = readable
                    options.includeSourceDetails = true; options.includeMetadata = true
                    try write("\(layout.rawValue)-\(format.rawValue)\(readable ? "-names" : "")") {
                        CSVExportWriter(directory: $0, baseName: "t", timeZone: TimeZone(secondsFromGMT: 0)!,
                                        options: options, categoryLabels: [sleep: [3: "asleepCore"]])
                    }
                }
            }
        }
        try write("json") { JSONExportWriter(directory: $0, baseName: "t") }
        try write("jsonl") { JSONLExportWriter(directory: $0, baseName: "t") }
        parts.append("=== name\n" + HealthExporter.timestamp(date(0), timeZone: TimeZone(secondsFromGMT: 0)!))
        return parts.joined(separator: "\n") + "\n"
    }

    @Test func filesAreTheSameInEveryLanguage() throws {
        let files = try Self.everyFile()
        if ProcessInfo.processInfo.environment["PULS_WRITE_EXPORT_FIXTURE"] == "1" {
            try FileManager.default.createDirectory(at: Self.fixture.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.write(to: Self.fixture, atomically: true, encoding: .utf8)
        }
        let expected = try String(contentsOf: Self.fixture, encoding: .utf8)
        #expect(files == expected, "in \(Locale.current.identifier)")
    }

    /// Chosen in the app, with the iPhone still in English.
    @Test(arguments: ["de", "ar"]) func filesAreTheSameWhenTheAppHasItsOwnLanguage(_ code: String) throws {
        let expected = try String(contentsOf: Self.fixture, encoding: .utf8)
        let files = try AppLanguage.$testChoice.withValue(code) {
            #expect(AppLanguage.locale.language.languageCode?.identifier == code)
            return try Self.everyFile()
        }
        #expect(files == expected)
    }

    /// The run in another language is only worth something if it is in one.
    @Test func theRunIsInTheLanguageAskedFor() {
        if let language = ProcessInfo.processInfo.environment["PULS_LANGUAGE"] {
            #expect(Locale.current.language.languageCode?.identifier == language)
        }
    }
}

@Suite struct AppLanguageTests {
    private let speaks = ["en", "de", "ar", "zh-Hans"]

    @Test func theChoiceCountsUntilTheIPhoneSaysOtherwise() {
        let choice = AppLanguage.Choice(code: "de", iPhoneLanguage: "en")
        #expect(choice.valid(iPhoneLanguage: "en", available: speaks) == choice)
        #expect(choice.valid(iPhoneLanguage: "ar", available: speaks) == nil, "Changed in the iPhone's Settings since")
        #expect(choice.valid(iPhoneLanguage: "de", available: speaks) == nil)
        #expect(AppLanguage.Choice(code: "de", iPhoneLanguage: nil).valid(iPhoneLanguage: "ar", available: speaks) != nil)
    }

    @Test func anUnknownLanguageIsNoChoice() throws {
        #expect(AppLanguage.Choice(code: "xx", iPhoneLanguage: "en").valid(iPhoneLanguage: "en", available: speaks) == nil)
        #expect(AppLanguage.Choice(code: "", iPhoneLanguage: "en").valid(iPhoneLanguage: "en", available: speaks) == nil)

        let name = "language-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(AppLanguage.load(from: defaults) == nil)
        AppLanguage.save(.init(code: "xx", iPhoneLanguage: AppLanguage.iPhoneLanguage), in: defaults)
        #expect(AppLanguage.load(from: defaults) == nil)
        #expect(defaults.string(forKey: AppLanguage.choiceKey) == nil, "Forgotten, not asked again at every launch")
    }

    @Test func theRestStaysAsOnTheIPhone() {
        var parts = Locale.Components(identifier: "en_US")
        parts.hourCycle = .zeroToTwentyThree
        parts.measurementSystem = .metric
        parts.calendar = .buddhist
        let locale = AppLanguage.locale(for: "de", on: Locale(components: parts))
        #expect(locale.language.languageCode == .german)
        #expect(locale.region == .unitedStates)
        #expect(locale.hourCycle == .zeroToTwentyThree)
        #expect(locale.measurementSystem == .metric)
        #expect(locale.calendar.identifier == .buddhist)

        let american = AppLanguage.locale(for: "zh-Hans", on: Locale(identifier: "en_US"))
        #expect(american.language.script == .hanSimplified)
        #expect(american.measurementSystem == .us)
        #expect(american.hourCycle == .oneToTwelve)
        let digits = AppLanguage.locale(for: "de", on: Locale(identifier: "en_US@numbers=deva"))
        #expect(digits.numberingSystem.identifier == "deva")
    }

    @Test func textsDatesAndNumbersFollowTheChoice() {
        let steps = HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierStepCount")!
        AppLanguage.$testChoice.withValue("de") {
            #expect(steps.localizedName == "Schritte")
            #expect(1.5.shown(.number.precision(.fractionLength(1))) == 1.5.formatted(.number.precision(.fractionLength(1)).locale(AppLanguage.locale)))
            #expect(Date(timeIntervalSince1970: 1_750_000_000).shown(.dateTime.month(.wide)) == "Juni")
            #expect(["A", "B"].joinedByAnd == "A und B")
            #expect(AppLanguage.name(of: "ar") == "Arabisch")
            #expect(steps.displayName == "Steps", "What is sent and logged")
            #expect(!AppLanguage.isRightToLeft)
        }
        AppLanguage.$testChoice.withValue("ar") { #expect(AppLanguage.isRightToLeft) }
        #expect(AppLanguage.ownName(of: "de") == "Deutsch")
        #expect(AppLanguage.ownName(of: "fr") == "Français")
    }

    @Test func withoutAChoiceItIsTheIPhones() {
        #expect(AppLanguage.choice == nil)
        #expect(AppLanguage.locale == .current)
        #expect(AppLanguage.code == AppLanguage.iPhoneLanguage)
    }
}

@Suite struct LocalizedNameTests {
    /// `scripts/gen-health-type-strings.py` writes the catalog; a type it has
    /// not seen would show English in every language.
    @Test(.enabled(if: Bundle.module.preferredLocalizations.first == "en"))
    func englishNamesAreTheCatalogsOwn() {
        for type in HealthTypeCatalog.definitions {
            #expect(type.localizedName == type.displayName)
            #expect(type.group.localizedName == type.group.rawValue)
        }
    }

    @Test func logsStayEnglish() {
        #expect(TransportError.notConfigured.logDescription == "Server URL or auth token not configured")
        #expect(TransportError.serverError(status: 1_401, body: "no").logDescription == "Server returned 1401: no")
    }
}

@Suite struct SyncFailureKindTests {
    @Test func errorsHaveTheirKind() {
        #expect(SyncFailureKind(TransportError.network(URLError(.timedOut))) == .network)
        #expect(SyncFailureKind(TransportError.serverError(status: 401, body: "")) == .rejectedToken)
        #expect(SyncFailureKind(TransportError.serverError(status: 403, body: "")) == .forbidden)
        #expect(SyncFailureKind(TransportError.serverError(status: 500, body: "")) == .other)
        #expect(SyncFailureKind.rejectedToken.isRefusal && SyncFailureKind.forbidden.isRefusal)
        #expect(!SyncFailureKind.network.isRefusal && !SyncFailureKind.other.isRefusal)
    }

    /// 2.7 saved the English text alone.
    @Test(arguments: [
        ("Network error: The Internet connection appears to be offline.", SyncFailureKind.network),
        ("Server returned 401: unauthorized", .rejectedToken),
        ("Server returned 403: token is bound to another device", .forbidden),
        ("Server returned 500: oops", .other),
        ("Health access has not been requested.", .other),
    ])
    func messagesSavedByOlderVersionsKeepTheirMeaning(text: String, kind: SyncFailureKind) throws {
        var state = TypeSyncState(identifier: "type")
        state.lastError = text
        let saved = try JSONEncoder.puls.encode(state)
        #expect(!String(decoding: saved, as: UTF8.self).contains("lastErrorKind"))
        let read = try JSONDecoder.puls.decode(TypeSyncState.self, from: saved)
        #expect(read.failureKind == kind)
    }

    /// A message in the phone's language, which nothing may read.
    @Test func theStoredKindDecidesNotTheText() {
        var state = TypeSyncState(identifier: "type")
        state.lastError = "Der Server hat mit 401 geantwortet"
        state.lastErrorKind = .rejectedToken
        #expect(state.failureKind == .rejectedToken)
        #expect(state.readableError == ConnectionTestResult.tokenRejected.message)
        state.lastError = nil
        #expect(state.failureKind == nil)
    }
}

/// Numbers typed into a sentence have the digits of the region, or those the
/// iPhone was told to use, like every number that is formatted.
@Suite struct RegionDigitTests {
    private func shown(_ text: String, _ locale: Locale) -> String { AppLanguage.digits(in: text, locale: locale) }

    @Test func arabicFollowsTheRegion() {
        // Arabic on the iPhone, and Arabic chosen in the app on an English one.
        for region in ["SA", "EG"] {
            for locale in [Locale(identifier: "ar_\(region)"), AppLanguage.locale(for: "ar", on: Locale(identifier: "en_\(region)"))] {
                #expect(shown("آخر 30 يومًا", locale) == "آخر ٣٠ يومًا")
                #expect(shown("1,000,000 صف", locale) == "١٬٠٠٠٬٠٠٠ صف")
                #expect(30.formatted(.number.locale(locale)) == "٣٠")
            }
        }
        for region in ["AE", "MA"] {
            for locale in [Locale(identifier: "ar_\(region)"), AppLanguage.locale(for: "ar", on: Locale(identifier: "en_\(region)"))] {
                #expect(shown("آخر 30 يومًا", locale) == "آخر 30 يومًا")
                #expect(shown("1,000,000 صف", locale) == "1,000,000 صف")
                #expect(30.formatted(.number.locale(locale)) == "30")
            }
        }
    }

    @Test func theIPhonesOwnSettingWins() {
        #expect(shown("آخر 30 يومًا", Locale(identifier: "ar_SA@numbers=latn")) == "آخر 30 يومًا")
        #expect(shown("آخر 30 يومًا", Locale(identifier: "ar_AE@numbers=arab")) == "آخر ٣٠ يومًا")
        #expect(shown("30 days", AppLanguage.locale(for: "ar", on: Locale(identifier: "en_SA@numbers=latn"))) == "30 days")
    }

    @Test func theOtherLanguagesStayAsTheyAre() {
        for language in ["en", "de", "es", "fr", "he", "it", "ja", "ko", "nl", "pl", "pt-BR", "ru", "tr", "uk", "zh-Hans", "zh-Hant"] {
            let locale = Locale(identifier: Locale.Language(identifier: language).maximalIdentifier)
            #expect(shown("1,000,000 rows, 30 days", locale) == "1,000,000 rows, 30 days")
        }
    }

    /// Names, codes and addresses keep the digits they were written with.
    @Test func onlyATextOfOursWithNothingInserted() {
        #expect(AppLanguage.hasOnlyOurDigits("Last 30 days"))
        #expect(!AppLanguage.hasOnlyOurDigits("Connected to %@"))
        #expect(!AppLanguage.hasOnlyOurDigits("Open this: https://example.org/1"))
    }
}

import Foundation
import Testing
@testable import PulsHealthSync

/// Checks that a file is XML, and collects what its elements hold.
private final class XMLReader: NSObject, XMLParserDelegate {
    private(set) var texts: [String: [String]] = [:]
    private(set) var attributes: [String: [[String: String]]] = [:]
    private var open: [String] = []
    private var text = ""

    static func read(_ data: Data) throws -> XMLReader {
        let reader = XMLReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else { throw parser.parserError ?? CocoaError(.fileReadCorruptFile) }
        return reader
    }

    func parser(
        _: XMLParser, didStartElement name: String, namespaceURI _: String?, qualifiedName _: String?,
        attributes: [String: String]
    ) {
        open.append(name)
        text = ""
        self.attributes[name, default: []].append(attributes)
    }

    func parser(_: XMLParser, foundCharacters string: String) { text += string }

    func parser(_: XMLParser, didEndElement name: String, namespaceURI _: String?, qualifiedName _: String?) {
        texts[name, default: []].append(text)
        open.removeLast()
        text = ""
    }
}

@Suite struct WorkoutFileTests {
    fileprivate static let start = Date(timeIntervalSince1970: 1_750_000_000)
    fileprivate static let heartRate = "HKQuantityTypeIdentifierHeartRate"
    fileprivate static let distance = "HKQuantityTypeIdentifierDistanceWalkingRunning"

    fileprivate static func workout(
        _ activity: String = "running", route: [RoutePoint] = [], series: [WorkoutSeriesPayload] = [],
        events: [WorkoutEvent]? = nil
    ) -> WorkoutContents {
        WorkoutContents(
            sample: SyncSample(
                uuid: UUID(), type: HealthTypeCatalog.workoutIdentifier, kind: .workout,
                start: start, end: start.addingTimeInterval(600), sourceName: "Apple Watch",
                workout: WorkoutDetail(
                    activityType: activity, duration: 600, totalEnergyKcal: 81.6, totalDistanceMeters: 1_850,
                    statisticsDetail: [heartRate: WorkoutStat(min: 90, avg: 141.4, max: 163)], events: events)),
            route: route, series: series)
    }

    /// A point every ten seconds, handed over out of order.
    fileprivate static func route(_ count: Int) -> [RoutePoint] {
        (0..<count).map { i in
            RoutePoint(
                t: start.addingTimeInterval(Double(i) * 10), lat: 42.35 + Double(i) * 0.000_1,
                lon: i == 0 ? -0.000_001 : -71.08, alt: i == 1 ? nil : 12.34)
        }.reversed()
    }

    fileprivate static func series(_ type: String, _ values: [(Double, Double)]) -> WorkoutSeriesPayload {
        WorkoutSeriesPayload(
            workoutUUID: UUID(), type: type,
            points: values.map { SeriesPoint(t: start.addingTimeInterval($0.0), value: $0.1) })
    }

    @Test func routeBecomesGPXWithHeartRate() throws {
        let workout = Self.workout(
            route: Self.route(12), series: [Self.series(Self.heartRate, [(0, 120.4), (12, 130.6)])])
        #expect(WorkoutFile.format(for: workout) == .gpx)
        let file = try XMLReader.read(WorkoutFile.data(for: workout))
        let points = try #require(file.attributes["trkpt"])
        #expect(points.count == 12)
        #expect(points[0] == ["lat": "42.3500000", "lon": "-0.0000010"], "in time order, and never 1e-06")
        #expect(file.texts["ele"]?.count == 11, "a point without an altitude has none")
        #expect(file.texts["time"]?[1] == "2025-06-15T15:06:40Z")
        #expect(file.texts["name"] == ["Running"])
        #expect(file.texts["type"] == ["running"])
        // The reading at 12 s speaks for the points up to 42 s, and no further.
        #expect(file.texts["gpxtpx:hr"] == ["120", "131", "131", "131", "131"])
        #expect(file.attributes["trkseg"]?.count == 1)
    }

    @Test func pauseStartsANewSegment() {
        let pause = WorkoutEvent(type: "pause", start: Self.start.addingTimeInterval(35))
        let lap = WorkoutEvent(type: "lap", start: Self.start.addingTimeInterval(55))
        let early = WorkoutEvent(type: "pause", start: Self.start.addingTimeInterval(-5))
        let segments = WorkoutFile.segments(of: Self.workout(route: Self.route(10), events: [lap, pause, early]))
        #expect(segments.map(\.count) == [4, 6])
    }

    @Test func workoutWithoutRouteBecomesTCX() throws {
        let workout = Self.workout(
            "strength_training",
            series: [
                Self.series(Self.heartRate, [(-20, 80), (5, 100), (65, 300)]),
                Self.series(Self.distance, [(0, 10), (60, 15)]),
            ])
        #expect(WorkoutFile.format(for: workout) == .tcx)
        let file = try XMLReader.read(WorkoutFile.data(for: workout))
        #expect(file.attributes["Activity"] == [["Sport": "Other"]])
        #expect(file.texts["TotalTimeSeconds"] == ["600.0"])
        #expect(file.texts["Calories"] == ["82"])
        #expect(file.texts["DistanceMeters"] == ["1850.0", "10.0", "25.0"], "the lap's, then how far it was at each point")
        #expect(file.texts["Value"] == ["141", "163", "100", "255"], "average, highest, then the readings, in one byte")
        #expect(file.attributes["Trackpoint"]?.count == 2, "none from before the workout")
    }

    @Test func workoutWithNoReadingsIsStillAFile() throws {
        let file = try XMLReader.read(WorkoutFile.data(for: Self.workout("cycling")))
        #expect(file.attributes["Activity"] == [["Sport": "Biking"]])
        #expect(file.attributes["Trackpoint"]?.count == 2)
    }

    @Test func namesSortAndSayWhatItWas() throws {
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        #expect(WorkoutFile.baseName(for: Self.workout("strength_training"), timeZone: zone)
            == "2025-06-15-1106-strength-training")
        #expect(WorkoutFile.name(of: "strength_training") == "Strength Training")
        #expect(WorkoutFile.name(of: "hiit") == "HIIT")
        #expect(WorkoutFile.name(of: "activity_99") == "Workout")
    }

    @Test func onlyAnExportOfWorkoutsWritesTheirFiles() {
        var selection = ExportSelection(types: [Self.heartRate], includeWorkoutFiles: true)
        #expect(!selection.writesWorkoutFiles)
        #expect(!selection.readsWorkoutRoutes)
        selection.types.insert(HealthTypeCatalog.workoutIdentifier)
        #expect(selection.writesWorkoutFiles)
        #expect(selection.readsWorkoutRoutes)
        #expect(selection.readAuthorizationIdentifiers.contains(Self.distance))
    }
}

/// In the suite that runs one test at a time: these zip, and leave files where
/// `removeAllExports()` clears.
extension ExportZipTests {
    @Test func allDataHoldsTheFileTheTablesAndTheJSON() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("workout-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let workout = WorkoutFileTests.workout(
            route: WorkoutFileTests.route(9_000), series: [WorkoutFileTests.series(WorkoutFileTests.heartRate, [(0, 120)])])
        let url = try await HealthExporter.write(
            workout, as: .allData, to: directory, csvOptions: .init(), categoryLabels: [:])
        let name = WorkoutFile.baseName(for: workout)
        #expect(url.lastPathComponent == "\(name).zip")
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["\(name).zip"])
        let archive = try Data(contentsOf: url)
        for entry in ["\(name).gpx", "\(name).json", "\(name)-workouts.csv", "\(name)-workout_routes.csv", "\(name)-workout_series.csv"] {
            #expect(archive.range(of: Data("\(name)/\(entry)".utf8)) != nil, "\(entry) is missing")
        }
    }

    @Test func stagedWorkoutFilesGoWithoutTouchingAnExport() async throws {
        let export = HealthExporter.stagingRoot.appendingPathComponent("puls-export-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: export, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: export) }
        let url = try await HealthExporter.stage(WorkoutFileTests.workout(route: WorkoutFileTests.route(3)), as: .activityFile)
        #expect(url.pathExtension == "gpx")
        #expect(FileManager.default.fileExists(atPath: url.path))
        HealthExporter.removeWorkoutFiles()
        #expect(!FileManager.default.fileExists(atPath: url.path))
        #expect(FileManager.default.fileExists(atPath: export.path))
    }
}

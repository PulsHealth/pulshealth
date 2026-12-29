import Foundation
import HealthKit

/// One workout's files, staged like an export's (`HealthExporter.stagingRoot`)
/// until the share sheet is done with them.
public enum WorkoutShare: String, Sendable, Identifiable {
    /// One file for a training app (`WorkoutFile`).
    case activityFile
    /// A ZIP with that file, the workout's tables as CSV and all of it as JSON.
    case allData

    public var id: Self { self }
}

extension HealthExporter {
    /// Writes one workout to a directory of its own and returns the file to
    /// share. Reads nothing: `contents` is all there is. `removeWorkoutFiles`
    /// deletes it; so does `removeAllExports()`.
    public static func stage(
        _ workout: WorkoutContents, as share: WorkoutShare,
        csvOptions: ExportCSVOptions = .init(), categoryLabels: [String: [Int: String]] = [:]
    ) async throws -> URL {
        let directory = stagingRoot.appendingPathComponent(
            "\(workoutDirectoryPrefix)\(UUID().uuidString)", isDirectory: true)
        do {
            return try await write(workout, as: share, to: directory, csvOptions: csvOptions, categoryLabels: categoryLabels)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error is CancellationError ? error : HealthExportError.writeFailed(
                ErrorScrubber.describe(error, limit: ErrorScrubber.displayLimit))
        }
    }

    /// Deletes what `stage` wrote, and nothing of an export.
    public static func removeWorkoutFiles() {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: stagingRoot.path)) ?? []
        for name in names where name.hasPrefix(workoutDirectoryPrefix) {
            try? FileManager.default.removeItem(at: stagingRoot.appendingPathComponent(name))
        }
    }

    private static let workoutDirectoryPrefix = "workout-"

    /// The same into a directory of the caller's, which makes it if it is not
    /// there yet and is the caller's to clean up.
    public static func write(
        _ workout: WorkoutContents, as share: WorkoutShare, to directory: URL,
        csvOptions: ExportCSVOptions = .init(), categoryLabels: [String: [Int: String]] = [:]
    ) async throws -> URL {
        let name = WorkoutFile.baseName(for: workout)
        guard share == .allData else {
            try makeDirectory(directory)
            return try writeActivityFile(workout, named: name, in: directory).url
        }
        let folder = directory.appendingPathComponent(name, isDirectory: true)
        try makeDirectory(folder)
        _ = try writeActivityFile(workout, named: name, in: folder)
        var options = csvOptions
        // One workout is a few small tables, whatever a large export is split into.
        options.layout = .datasets
        options.rowsPerFile = nil
        let payloads = stride(from: 0, to: workout.route.count, by: RoutePayload.maxPointsPerPayload).map {
            RoutePayload(
                workoutUUID: workout.sample.uuid,
                points: Array(workout.route[$0 ..< min($0 + RoutePayload.maxPointsPerPayload, workout.route.count)]))
        }
        for format in [ExportFormat.csv, .json] {
            // Whoever gets a workout learns nothing of the phone: the ID is made up.
            let transport = ExportFileTransport(
                format: format, directory: folder, baseName: name,
                csvOptions: options, categoryLabels: categoryLabels)
            do {
                _ = try await transport.upload(SyncBatch(
                    deviceID: UUID().uuidString, type: HealthTypeCatalog.workoutIdentifier, reason: .manual,
                    samples: [workout.sample], deletions: [], routes: payloads, series: workout.series))
                _ = try await transport.finish()
            } catch {
                await transport.abort()
                throw error
            }
        }
        let zip = directory.appendingPathComponent("\(name).zip")
        _ = try await ExportZipper.zip(folder: folder, to: zip)
        try? FileManager.default.removeItem(at: folder)
        return zip
    }

    // MARK: - A file per workout of an export

    /// The folder in an export that holds a file for each workout.
    static let workoutFilesFolder = "workout-files"

    /// Writes the range's workouts one at a time. A workout that cannot be read
    /// is reported, and does not end the export.
    static func writeWorkoutFiles(
        from start: Date, to end: Date?, in contentDirectory: URL, healthStore: HKHealthStore
    ) async throws -> (files: [ExportedFile], issues: [ExportIssue]) {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let workouts: [HKWorkout]
        do {
            workouts = try await HKSampleQueryDescriptor(
                predicates: [.workout(predicate)], sortDescriptors: [SortDescriptor(\.startDate, order: .forward)])
                .result(for: healthStore)
        } catch {
            try Task.checkCancellation()
            return ([], [workoutFileIssue(missing: nil, error)])
        }
        guard !workouts.isEmpty else { return ([], []) }
        let folder = contentDirectory.appendingPathComponent(workoutFilesFolder, isDirectory: true)
        var files: [ExportedFile] = []
        var used: Set<String> = []
        var missing = 0
        var firstError: Error?
        do { try makeDirectory(folder) } catch { throw writeFailure(error) }
        for workout in workouts {
            try Task.checkCancellation()
            let contents: WorkoutContents
            do {
                guard let read = try await HealthExplorer.contents(of: workout, in: healthStore) else { continue }
                contents = read
            } catch {
                try Task.checkCancellation()
                missing += 1
                firstError = firstError ?? error
                continue
            }
            // Two watches can start one in the same minute.
            let base = WorkoutFile.baseName(for: contents)
            var name = base, number = 2
            while !used.insert(name).inserted {
                name = "\(base)-\(number)"
                number += 1
            }
            do { files.append(try writeActivityFile(contents, named: name, in: folder)) } catch { throw writeFailure(error) }
        }
        return (files, firstError.map { [workoutFileIssue(missing: missing, $0)] } ?? [])
    }

    private static func workoutFileIssue(missing: Int?, _ error: Error) -> ExportIssue {
        let reason = ErrorScrubber.describe(error, limit: ErrorScrubber.displayLimit)
        let english = ErrorScrubber.describeInEnglish(error, limit: ErrorScrubber.displayLimit)
        func text(_ reason: String) -> LocalizedStringResource {
            guard let missing else {
                return LocalizedStringResource(
                    "No workout files: \(reason)", bundle: .package,
                    comment: "An export was to have a file for each workout and has none. Then the reason.")
            }
            return LocalizedStringResource(
                "\(missing) workouts have no file: \(reason)", bundle: .package,
                comment: "An export has a file for each workout but these. Then the reason.")
        }
        return ExportIssue(type: HealthTypeCatalog.workoutIdentifier, text(reason), english: text(english))
    }

    private static func writeFailure(_ error: Error) -> HealthExportError {
        .writeFailed(ErrorScrubber.describe(error, limit: ErrorScrubber.displayLimit))
    }

    private static func writeActivityFile(
        _ workout: WorkoutContents, named name: String, in directory: URL
    ) throws -> ExportedFile {
        let url = directory.appendingPathComponent("\(name).\(WorkoutFile.format(for: workout).rawValue)")
        let data = WorkoutFile.data(for: workout)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        return ExportedFile(
            url: url, dataset: nil, bytes: Int64(data.count), type: HealthTypeCatalog.workoutIdentifier)
    }

    private static func makeDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(
            at: url, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
    }
}

import AppIntents
import Foundation
import PulsHealthSync

// What PulsHealth's Shortcuts actions do. Those about connections are in both
// apps; PulsHealth Share answers the same calls in its own `AppModel`.
extension AppModel {
    private static let serverPrefix = "server."

    func shortcutConnections() async -> [ShortcutConnection] {
        await start()
        var found: [ShortcutConnection] = []
        for server in connections {
            await server.refresh()
            found.append(ShortcutConnection(
                id: Self.serverPrefix + server.id.uuidString, name: server.name,
                status: server.connectionStatus, lastSync: server.lastSync))
        }
        return found + (await memberships.shortcutConnections(policy: sharingPolicy))
    }

    func canReadHealth() async -> Bool { await engine.isHealthDataAccessible() }

    /// The servers one after another and the shares beside them, as when the
    /// app is opened. Pauses and the plan are checked again on the way.
    func syncForShortcut(_ ids: [String]) async {
        async let shares: Void = memberships.syncForShortcut(ids)
        for server in servers where ids.contains(Self.serverPrefix + server.id.uuidString) {
            await server.syncNow(trigger: "shortcut")
            // Nothing was started if one ran already; that one counts as well.
            while server.isSyncingAll, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
        }
        await shares
    }

    func pauseForShortcut(_ id: String) async {
        if let server = servers.first(where: { Self.serverPrefix + $0.id.uuidString == id }) {
            await server.pause()
        } else {
            await memberships.pauseForShortcut(id)
        }
    }

    // MARK: - Files

    /// An export for a shortcut: never the Export tab's draft or files, and like
    /// every export apart from what is synced (`HealthExporter`).
    func exportForShortcut(
        _ request: ExportRequest, allowsIncomplete: Bool, progress: ExportProgressHandler? = nil
    ) async throws -> [IntentFile] {
        guard !request.selection.isEmpty else {
            throw ShortcutProblem(String(localized: "Choose raw samples or aggregates to export."))
        }
        try await checkShortcutHistory(from: request.startDate)
        var request = request
        request.deviceID = await engine.store.deviceID
        let folder = try ShortcutFiles.makeFolder()
        ShortcutFiles.running += 1
        defer { ShortcutFiles.running -= 1 }
        request.outputDirectory = folder
        await engine.eventLog.log(.info, "Export for a shortcut started")
        do {
            let result = try await HealthExporter().run(request, progress: progress)
            await engine.eventLog.log(
                result.isComplete ? .info : .warn,
                "Export for a shortcut finished: \(result.writtenRows.logString) rows, \(result.duration.logDuration)"
                    + (result.isComplete ? "" : " — incomplete"))
            // Less history than asked for is what the person set in iOS's
            // Settings, and stays so; anything else missing may be a mishap.
            if !allowsIncomplete, !result.failures.isEmpty || !result.unmappableSamples.isEmpty {
                throw ShortcutProblem(Self.incomplete(result))
            }
            return result.files.map { IntentFile(fileURL: $0) }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            if let copy = ExportFailureCopy(error: error), !(error is ShortcutProblem) {
                await engine.eventLog.log(.error, "Export for a shortcut failed")
                throw ShortcutProblem(copy.message)
            }
            throw error
        }
    }

    private static func incomplete(_ result: ExportResult) -> String {
        let types = Set(result.failures.compactMap(\.type)).union(result.unmappableSamples.keys)
        let names = types.map(HealthTypeCatalog.localizedName(for:)).sorted().prefix(3)
        guard !names.isEmpty else {
            return String(localized: "Some of the data could not be read. Turn on Allow Incomplete Files to get the rest anyway.", comment: "Allow Incomplete Files is an option of the same Shortcuts action")
        }
        return String(
            localized: "Could not read everything: \(Array(names).joinedByCommas). Turn on Allow Incomplete Files to get the rest anyway.",
            comment: "%@ is a list of health data types. Allow Incomplete Files is an option of the same Shortcuts action")
    }

    func workoutsForShortcut(
        from start: Date?, to end: Date?, activity: String?, latestOnly: Bool, as share: WorkoutShare,
        progress: ExportProgressHandler? = nil
    ) async throws -> [IntentFile] {
        let policy = await subscriptions.currentPolicy()
        if !latestOnly { try await checkShortcutHistory(from: start) }
        guard await canReadHealth() else {
            throw ShortcutProblem(String(localized: "Unlock your iPhone to read Health data, then try again."))
        }
        let explorer = HealthExplorer()
        do {
            var found = try await explorer
                .workoutReadings(from: start ?? HealthExplorer.allTimeStart, to: end ?? Date())
                .filter { activity == nil || $0.activity == activity }
                .sorted { $0.start < $1.start }
            if latestOnly {
                guard let last = found.last else { throw ShortcutProblem(String(localized: "No workout found.")) }
                try await checkShortcutHistory(from: last.start)
                found = [last]
            }
            let folder = try ShortcutFiles.makeFolder()
            var files: [IntentFile] = []
            for (number, reading) in found.enumerated() {
                try Task.checkCancellation()
                progress?(ExportProgress(phase: .workoutFiles))
                guard policy.allowsExport(start: reading.start),
                      let contents = try await explorer.workoutContents(id: reading.id) else { continue }
                // A folder each: two can start in the same minute.
                files.append(IntentFile(fileURL: try await HealthExporter.write(
                    contents, as: share, to: folder.appending(path: "\(number)", directoryHint: .isDirectory),
                    csvOptions: export.draft.csvOptions, categoryLabels: TypeKnowledge.exportCategoryLabels)))
            }
            return files
        } catch let problem as ShortcutProblem {
            throw problem
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ShortcutProblem(ExploreModel.friendlyMessage(for: error))
        }
    }

    /// The Export tab's limit.
    private func checkShortcutHistory(from start: Date?) async throws {
        guard await subscriptions.currentPolicy().allowsExport(start: start) else {
            throw ShortcutProblem(String(localized: "Data older than 30 days needs PulsHealth Pro. Choose a shorter range, or get Pro in the app."))
        }
    }
}

/// The files Shortcuts was given. iOS doesn't tell the app when the next step
/// has them, so they go with the next run or launch an hour later or more.
@MainActor
enum ShortcutFiles {
    /// While it isn't zero, `HealthExporter.removeAllExports()` would delete
    /// what a running export works with.
    static var running = 0

    static let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("PulsHealthShortcuts", isDirectory: true)

    static func makeFolder() throws -> URL {
        removeOld()
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        return folder
    }

    static func removeOld(now: Date = Date()) {
        let keys: Set<URLResourceKey> = [.creationDateKey]
        for folder in (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys))) ?? [] {
            let made = (try? folder.resourceValues(forKeys: keys))?.creationDate ?? .distantPast
            if now.timeIntervalSince(made) > 3_600 { try? FileManager.default.removeItem(at: folder) }
        }
    }
}

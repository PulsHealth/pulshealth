import AppIntents
import PulsHealthSync

struct SyncNowIntent: AppIntent {
    static let title: LocalizedStringResource = "Sync Now"
    static let description = IntentDescription(
        "Sends new health data to your connections.", categoryName: "Connections", resultValueName: "Sync Status")

    // Left empty it stands for all of them, which is what its name says then.
    @Parameter(title: "All Connections")
    var connection: ConnectionEntity?

    @Dependency private var app: AppModel

    static var parameterSummary: some ParameterSummary {
        Summary("Sync \(\.$connection)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[SyncStatusEntity]> {
        let chosen = try await app.shortcutConnections(connection)
        // One that is paused is left alone, and only said when it was meant.
        let ready = chosen.filter { $0.status != .paused && $0.status != .pausedByPlan }
        if ready.isEmpty, let first = chosen.first {
            throw ShortcutProblem(chosen.count > 1
                ? String(localized: "All connections are paused.")
                : String(localized: "“\(first.name)” is paused. You can resume it in the app.", comment: "%@ is the name of a server or a business"))
        }
        guard await app.canReadHealth() else {
            throw ShortcutProblem(String(localized: "Unlock your iPhone to read Health data, then try again."))
        }
        let app = app
        await ShortcutTime.wait(for: Task { await app.syncForShortcut(ready.map(\.id)) })
        let ids = Set(chosen.map(\.id))
        return .result(value: await app.shortcutConnections().filter { ids.contains($0.id) }.map(SyncStatusEntity.init))
    }
}

struct GetSyncStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Sync Status"
    static let description = IntentDescription(
        "Gets when your health data was last sent, and whether a connection is paused or needs attention.",
        categoryName: "Connections", resultValueName: "Sync Status")

    @Parameter(title: "All Connections")
    var connection: ConnectionEntity?

    @Dependency private var app: AppModel

    static var parameterSummary: some ParameterSummary {
        Summary("Get sync status of \(\.$connection)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[SyncStatusEntity]> {
        .result(value: try await app.shortcutConnections(connection).map(SyncStatusEntity.init))
    }
}

/// There is no action to resume: only the person, in the app, ends a pause.
struct PauseIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause Sync"
    static let description = IntentDescription(
        "Stops sending to a server, or sharing with someone, until you resume it in the app.", categoryName: "Connections")

    @Parameter(title: "Connection")
    var connection: ConnectionEntity

    @Dependency private var app: AppModel

    static var parameterSummary: some ParameterSummary {
        Summary("Pause \(\.$connection)")
    }

    func perform() async throws -> some IntentResult {
        for one in try await app.shortcutConnections(connection) where one.status != .paused {
            await app.pauseForShortcut(one.id)
        }
        return .result()
    }
}

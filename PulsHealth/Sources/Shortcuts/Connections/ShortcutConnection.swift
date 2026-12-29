import AppIntents
import Foundation
import PulsHealthSync

/// A server, or a business the person shares with: what Sync Now, Get Sync
/// Status and Pause can be about. Each app says which it has
/// (`AppModel.shortcutConnections`).
struct ShortcutConnection: Sendable {
    /// "server." or "sharing.", then the connection's own ID. A shortcut keeps it.
    var id: String
    var name: String
    var status: ConnectionStatus
    var lastSync: Date?

    var needsAttention: Bool {
        switch status {
        case .needsAttention, .refused, .checkHealthAccess, .pausedByPlan: true
        default: false
        }
    }
}

struct ConnectionEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Connection"
    static let defaultQuery = ConnectionQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: .verbatim(name)) }
}

struct ConnectionQuery: EntityQuery {
    @Dependency private var app: AppModel

    func entities(for identifiers: [String]) async throws -> [ConnectionEntity] {
        await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async -> [ConnectionEntity] {
        await app.shortcutConnections().map { ConnectionEntity(id: $0.id, name: $0.name) }
    }
}

/// What Get Sync Status and Sync Now give to the next step.
struct SyncStatusEntity: TransientAppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Sync Status"

    @Property(title: "Name") var name: String
    @Property(title: "Status") var status: String
    @Property(title: "Last Sync") var lastSync: Date?
    @Property(title: "Up to Date") var isUpToDate: Bool
    @Property(title: "Paused") var isPaused: Bool
    @Property(title: "Needs Attention") var needsAttention: Bool

    init() {}

    init(_ connection: ShortcutConnection) {
        name = connection.name
        status = connection.status.label
        lastSync = connection.lastSync
        isUpToDate = connection.status.tone == .good && connection.lastSync != nil
        isPaused = connection.status == .paused
        needsAttention = connection.needsAttention
    }

    var displayRepresentation: DisplayRepresentation {
        let when = lastSync.map { $0.shown(date: .abbreviated, time: .shortened) }
        return DisplayRepresentation(
            title: .verbatim(name), subtitle: .verbatim([status, when].compactMap(\.self).joined(separator: " · ")))
    }
}

extension AppModel {
    /// The one chosen, or every one. A shortcut can outlive its connection.
    func shortcutConnections(_ chosen: ConnectionEntity?) async throws -> [ShortcutConnection] {
        let all = await shortcutConnections()
        guard !all.isEmpty else {
            throw ShortcutProblem(String(localized: "Nothing is connected yet. Open \(AppName.current) to add a connection."))
        }
        guard let chosen else { return all }
        guard let one = all.first(where: { $0.id == chosen.id }) else {
            throw ShortcutProblem(String(
                localized: "“\(chosen.name)” is no longer connected.",
                comment: "%@ is the name of a server or a business"))
        }
        return [one]
    }
}

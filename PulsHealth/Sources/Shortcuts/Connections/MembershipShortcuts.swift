import Foundation
import PulsHealthSync

// The businesses the person shares with, for the Shortcuts actions of both apps.
extension MembershipModel {
    private static let prefix = "sharing."

    func shortcutConnections(policy: SyncAccessPolicy) async -> [ShortcutConnection] {
        await start()
        return connections.filter { !$0.isOver }.map { record in
            ShortcutConnection(
                id: Self.prefix + record.id.uuidString,
                name: String(localized: "Sharing with \(record.business)", comment: "%@ is the name of a business or a study"),
                status: record.status(isSyncing: syncing.contains(record.id), policy: policy), lastSync: record.lastSent)
        }
    }

    /// Returns once those it started are through.
    func syncForShortcut(_ ids: [String]) async {
        let mine = ids.compactMap(Self.id)
        for id in mine { sync(id) }
        while !syncing.isDisjoint(with: mine), !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
    }

    func pauseForShortcut(_ id: String) async {
        guard let id = Self.id(id) else { return }
        await pause(id)
    }

    private static func id(_ text: String) -> UUID? {
        text.hasPrefix(prefix) ? UUID(uuidString: String(text.dropFirst(prefix.count))) : nil
    }
}

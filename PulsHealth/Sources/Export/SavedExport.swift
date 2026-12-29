import Foundation
import PulsHealthSync

/// An export kept under a name, to be made again without choosing it all again:
/// what to export, the range and the format, never a reading.
///
/// In the app's preferences (`docs/privacy-policy.md`, "Exports"), so it moves
/// to a new iPhone with a backup. Only what is asked for is kept, never when it
/// last ran: every run covers its range up to now.
struct SavedExport: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var draft: ExportDraft

    private static let key = "export.saved"

    static var nameLabel: String {
        String(localized: LocalizedStringResource("savedExport.name", defaultValue: "Name", comment: "Label of a field: what the person calls an export they save, such as Training data"))
    }

    /// In the order the drawer shows them. One that cannot be read, from a
    /// version that knows more, does not take the others with it.
    static func load(from defaults: UserDefaults = .standard) -> [SavedExport] {
        struct Readable: Decodable {
            let export: SavedExport?
            init(from decoder: Decoder) { export = try? SavedExport(from: decoder) }
        }
        guard let data = defaults.data(forKey: key),
              let list = try? JSONDecoder().decode([Readable].self, from: data) else { return [] }
        return list.compactMap(\.export)
    }

    static func store(_ exports: [SavedExport], in defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(exports), forKey: key)
    }
}

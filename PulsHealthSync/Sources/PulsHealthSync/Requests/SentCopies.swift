import Foundation

/// One copy sent through a one-time link, for the person's own record. It
/// says where, when and which kinds of data. No reading, no count, no token.
public struct SentCopy: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    /// `host[:port][/path]` of the server.
    public var server: String
    /// The user the link sent as.
    public var userID: String
    public var sentAt: Date
    /// Local midnights: the first day sent, and the day after the last.
    public var start: Date
    public var end: Date
    /// Identifiers of the types in it, sorted.
    public var types: [String]
    /// False when it was stopped, or failed, before the last upload.
    public var isComplete: Bool

    public init(
        id: UUID = UUID(), server: String, userID: String, sentAt: Date = Date(),
        dates: Range<Date>, types: [String], isComplete: Bool
    ) {
        self.id = id
        self.server = server
        self.userID = userID
        self.sentAt = sentAt
        start = dates.lowerBound
        end = dates.upperBound
        self.types = types.sorted()
        self.isComplete = isComplete
    }
}

/// The list of sent copies, newest first, in one protected, backup-excluded
/// file. The person can remove an entry, which changes nothing on a server.
public struct SentCopies: Sendable {
    private let file: URL

    public init(directory: URL? = nil) {
        let directory = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SentCopies", isDirectory: true)
        file = directory.appendingPathComponent("sent-copies.json")
    }

    /// Nil when there is a file but it cannot be read now, before the first
    /// unlock above all. `save` must not follow, or it would replace the list.
    public func load() -> [SentCopy]? {
        switch ProtectedStateFile.read(file) {
        case .missing: return []
        case .unreadable: return nil
        case .data(let data): return (try? JSONDecoder.puls.decode([SentCopy].self, from: data)) ?? []
        }
    }

    public func save(_ copies: [SentCopy]) throws {
        ProtectedStateFile.prepareDirectory(file.deletingLastPathComponent())
        try ProtectedStateFile.write(JSONEncoder.puls.encode(copies), to: file)
    }
}

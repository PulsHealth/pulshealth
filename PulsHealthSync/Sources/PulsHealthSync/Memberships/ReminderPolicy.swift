import Foundation

/// How long a connection may go without data before the iPhone says so. Nothing
/// is sent for it: the iPhone sets its own notification (`docs/business.md`).
public struct ReminderPolicy: Codable, Sendable, Equatable {
    /// Nil for no reminders at all.
    public var afterDays: Int?
    /// Nil for one reminder and no more.
    public var repeatDays: Int?

    public init(afterDays: Int?, repeatDays: Int? = nil) {
        // The server's numbers are a business's choice; a zero would remind
        // people of a sync that has just worked.
        self.afterDays = afterDays.map { min(max($0, 1), 60) }
        self.repeatDays = self.afterDays == nil ? nil : repeatDays.map { min(max($0, 1), 60) }
    }

    public static let off = ReminderPolicy(afterDays: nil)
    /// Where nobody chose anything: once, after a week.
    public static let standard = ReminderPolicy(afterDays: 7)

    private enum CodingKeys: String, CodingKey { case afterDays, repeatDays }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            afterDays: try values.decode(Int.self, forKey: .afterDays),
            repeatDays: try values.decodeIfPresent(Int.self, forKey: .repeatDays))
    }

    /// `null` is off, so that it reads back as it was written.
    public func encode(to encoder: Encoder) throws {
        guard let afterDays else {
            var value = encoder.singleValueContainer()
            return try value.encodeNil()
        }
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(afterDays, forKey: .afterDays)
        try values.encodeIfPresent(repeatDays, forKey: .repeatDays)
    }
}

extension KeyedDecodingContainer {
    /// The compiler's own decoding calls this one. `null` turns reminders off; a
    /// server or a saved file from before there were any says nothing at all.
    func decode(_ type: ReminderPolicy.Type, forKey key: Key) throws -> ReminderPolicy {
        guard contains(key) else { return .standard }
        return try decodeIfPresent(ReminderPolicy.self, forKey: key) ?? .off
    }
}

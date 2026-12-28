import Foundation

/// What kind of failure a saved `lastError` is, for code that has to decide by
/// it. The text itself is for a person, in the language the phone had then.
///
/// A string underneath, so that a kind a later version adds still decodes.
public struct SyncFailureKind: RawRepresentable, Codable, Sendable, Hashable {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// The server was never reached.
    public static let network = SyncFailureKind(rawValue: "network")
    /// 401: the server does not accept the token, until someone changes it.
    public static let rejectedToken = SyncFailureKind(rawValue: "rejectedToken")
    /// 403: the token is not for this phone or this user.
    public static let forbidden = SyncFailureKind(rawValue: "forbidden")
    public static let other = SyncFailureKind(rawValue: "other")

    /// The server knows this phone's token no longer, or not for this phone.
    public var isRefusal: Bool { self == .rejectedToken || self == .forbidden }

    public init(_ error: any Error) {
        switch error {
        case TransportError.network: self = .network
        case TransportError.serverError(status: 401, _): self = .rejectedToken
        case TransportError.serverError(status: 403, _): self = .forbidden
        default: self = .other
        }
    }

    /// The kind of an error that 2.7 or older saved, which was the English
    /// text alone.
    init(savedText text: String) {
        if text.hasPrefix("Network error: ") {
            self = .network
        } else if text.hasPrefix("Server returned 401: ") {
            self = .rejectedToken
        } else if text.hasPrefix("Server returned 403: ") {
            self = .forbidden
        } else {
            self = .other
        }
    }

    static func saved(_ kind: SyncFailureKind?, text: String?) -> SyncFailureKind? {
        text.map { kind ?? SyncFailureKind(savedText: $0) }
    }
}

public extension TypeSyncState {
    /// What kind of failure `lastError` is; nil without one.
    var failureKind: SyncFailureKind? { .saved(lastErrorKind, text: lastError) }
    /// `lastError` for a person to read. The event log keeps the server's own answer.
    var readableError: String? {
        failureKind == .rejectedToken ? ConnectionTestResult.tokenRejected.message : lastError
    }
}

public extension AggregateSyncState {
    /// What kind of failure `lastError` is; nil without one.
    var failureKind: SyncFailureKind? { .saved(lastErrorKind, text: lastError) }
}

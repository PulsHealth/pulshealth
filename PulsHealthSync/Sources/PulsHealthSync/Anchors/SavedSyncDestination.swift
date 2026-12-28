import Foundation
import CryptoKit

/// A paired receiver. A store syncs with its active one; an app that syncs
/// several at once gives each a store of its own.
public struct SavedSyncDestination: Identifiable, Sendable, Equatable, Codable {
    public let id: UUID
    public let identity: ServerIdentity
    public let serverURL: URL
    public let userID: String
    /// Optional local label; never part of receiver identity or an upload.
    public var name: String? = nil
    public var displayName: String { name ?? identity.serverLabel }
    /// Stable across a retried migration or interrupted pairing. A credential
    /// never gets a new, unreachable random Keychain account on every retry.
    static func identifier(identity: ServerIdentity, deviceID: String) -> UUID {
        let parts = [deviceID, identity.host, identity.port.map(String.init) ?? "",
                     identity.path, identity.userID]
        let digest = Array(SHA256.hash(data: Data(parts.map { "\($0.utf8.count):\($0)" }.joined().utf8)))
        return UUID(uuid: (digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7],
                           digest[8], digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]))
    }

}

public enum SavedDestinationError: LocalizedFailure {
    case busy, readOnly, notFound, credential, persistence, invalidName

    public var text: LocalizedStringResource {
        switch self {
        case .invalidName:
            LocalizedStringResource("Use a connection name of up to 80 characters.", bundle: .package)
        case .busy:
            LocalizedStringResource("Wait for the current sync or connection request to finish before changing servers.", bundle: .package)
        case .readOnly:
            LocalizedStringResource("Sync settings could not be read. Unlock your device and reopen the app.", bundle: .package)
        case .notFound:
            LocalizedStringResource("This server is no longer connected.", bundle: .package)
        case .credential:
            LocalizedStringResource("The server’s token could not be read or removed. Please try again.", bundle: .package)
        case .persistence:
            LocalizedStringResource("The change could not be saved. Your server has not changed.", bundle: .package)
        }
    }
}

/// Every cursor is owned by a single receiver/user identity, including partial
/// full-pass and recent-window cursors. Configuration encoding omits credentials.
struct SavedDestinationState: Codable, Sendable {
    var destination: SavedSyncDestination
    var configuration: SyncConfiguration
    var typeStates: [String: TypeSyncState]
    var aggregateStates: [String: AggregateSyncState]
    var activitySummaryState: ActivitySummaryState
    var workoutRoutesState: WorkoutEnrichmentState
    var workoutStreamsState: WorkoutEnrichmentState
    /// Only used if the destination-specific Keychain item rejected a write.
    var fallbackAuthToken: String?
}

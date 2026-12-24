import Foundation

/// What this app calls itself, for sentences that send someone back to it.
/// PulsHealth and PulsHealth Share are built from some of the same screens.
enum AppName {
    static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "PulsHealth"
}

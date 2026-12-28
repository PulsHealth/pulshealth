import Foundation

/// How a connection is doing. Screens decide by the case; `label` is only for
/// reading and follows the phone's language.
enum ConnectionStatus {
    case finishSetup, paused, pausedByPlan, syncing, refused, needsAttention, active, synced
    case sent, ended, notApproved, checkHealthAccess
    case withdrawn, completed, notEnabledHere, scheduled

    enum Tone { case busy, attention, good, quiet }

    var tone: Tone {
        switch self {
        case .syncing: .busy
        case .paused, .needsAttention, .pausedByPlan, .checkHealthAccess, .finishSetup, .refused: .attention
        case .synced, .active: .good
        case .sent, .ended, .notApproved, .withdrawn, .completed, .notEnabledHere, .scheduled: .quiet
        }
    }

    var label: String {
        switch self {
        case .finishSetup: String(localized: "Finish setup", comment: "Status of a connection that is not set up yet")
        case .paused: String(localized: "Paused", comment: "Status of a connection")
        case .pausedByPlan: String(localized: "Paused by plan", comment: "Status of a connection: the free plan's limits stopped it")
        case .syncing: String(localized: "Syncing", comment: "Status of a connection")
        case .refused: String(localized: "No longer accepted", comment: "Status of a connection: the server takes no more data from this iPhone")
        case .needsAttention: String(localized: "Needs attention", comment: "Status of a connection")
        case .active: String(localized: "Active", comment: "Status of a connection")
        case .synced: String(localized: "Synced", comment: "Status of a connection: everything was sent")
        case .sent: String(localized: "Sent", comment: "Status of a connection: one copy was sent and nothing follows")
        case .ended: String(localized: "Ended", comment: "Status of a connection")
        case .notApproved: String(localized: "Not approved yet", comment: "Status of a connection: the business has to approve the person")
        case .checkHealthAccess: String(localized: "Check Health access", comment: "Status of a connection, and the link that explains it. Health is Apple's app.")
        case .withdrawn: String(localized: "Withdrawn", comment: "Status of a connection: the person stopped taking part")
        case .completed: String(localized: "Completed", comment: "Status of a connection")
        case .notEnabledHere: String(localized: "Not enabled on this iPhone", comment: "Status of a connection")
        case .scheduled: String(localized: "Scheduled", comment: "Status of a connection: it starts later")
        }
    }
}

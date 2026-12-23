import PulsHealthSync
import SwiftUI

// What the shared membership screens say in PulsHealth and not in PulsHealth
// Share, whose own is `Share/Sources/MemberPlan.swift`: a member of a business
// without a paid place falls back on this app's own plan, and can buy Pro.

extension AppModel {
    var sharingPolicy: SyncAccessPolicy { subscriptions.hasPro ? .unrestricted : .free }

    /// Whether joining should ask about notifications first.
    func shouldAskAboutNotifications(for invitation: MemberInvitation) -> Bool {
        !invitation.isOnce && reminders.shouldAsk(for: invitation.collection.reminders)
    }
}

enum MemberPlan {
    static let showsDestination = false
    static let ownPlan: String? = "Free"

    static func cost(_ business: String) -> String { "Covered by \(business)" }
    static func tooMany(limit: Int, excess: Int) -> String {
        "The Free plan sends up to \(limit) types. This needs \(excess) more."
    }
    static func uncovered(_ business: String, limit: Int) -> String {
        "\(business) no longer covers this, and the Free plan sends up to \(limit) types. Switch some off, or see Pro."
    }
    static func notificationQuestion(_ business: String) -> (title: String, detail: String, accept: String) {
        ("Keep your data flowing", "Get a reminder if \(business) stops getting your data.", "Turn On Reminders")
    }
    static func privacyNotes(_ business: String) -> [String] { [] }
}

/// The way to a plan without the limit, where there is one.
struct MemberPlanLink: View {
    enum Limit { case types, history }
    let limit: Limit

    var body: some View {
        NavigationLink("See PulsHealth Pro") { ProView(context: limit == .types ? .syncTypes : .syncHistory) }
    }
}

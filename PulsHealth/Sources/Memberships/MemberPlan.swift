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
    static var ownPlan: String? { String(localized: "Free", comment: "The name of the plan that costs nothing") }

    static func tooMany(limit: Int, excess: Int) -> String {
        String(localized: "The Free plan sends up to \(limit) types. This needs \(excess) more.", comment: "Both numbers count types of health data. Free is the name of a plan.")
    }
    static func uncovered(_ business: String, limit: Int) -> String {
        String(localized: "The Free plan sends up to \(limit) types. Switch some off, or see Pro.", comment: "Types of health data. Free and Pro are names of plans.")
    }
    static func notificationQuestion(_ business: String) -> (title: String, detail: String, accept: String) {
        (
            String(localized: "Keep your data flowing", comment: "Title of the question whether to turn on reminders"),
            String(localized: "Get a reminder if \(business) stops getting your data.", comment: "%@ is the name of a business"),
            String(localized: "Turn On Reminders", comment: "Button")
        )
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

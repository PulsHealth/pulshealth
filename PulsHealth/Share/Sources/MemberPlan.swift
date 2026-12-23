import PulsHealthSync
import SwiftUI

// What the screens shared with PulsHealth say in this app. It is free and sells
// nothing. A person the business has no paid place for can still share the free
// amount, and the wording never mentions a plan, a price or the business's bill.

extension AppModel {
    var sharingPolicy: SyncAccessPolicy { .free }

    /// Messages and surveys need them as much as reminders do.
    func shouldAskAboutNotifications(for invitation: MemberInvitation) -> Bool {
        !invitation.isOnce && reminders.status != .authorized
    }
}

enum MemberPlan {
    static let showsDestination = true
    static let ownPlan: String? = nil

    static func cost(_ business: String) -> String { "Free for you" }
    static func tooMany(limit: Int, excess: Int) -> String {
        "You can share up to \(limit) types here. Switch \(excess) off to continue."
    }
    static func uncovered(_ business: String, limit: Int) -> String {
        "You can share up to \(limit) types with \(business) now. Switch some off to go on."
    }
    static func notificationQuestion(_ business: String) -> (title: String, detail: String, accept: String) {
        ("Stay in touch", "Know when \(business) sends you something, or stops getting your data.", "Turn On Notifications")
    }
    static func privacyNotes(_ business: String) -> [String] {
        [
            "Answers to surveys go straight to \(business)’s server too. PulsHealth only learns that you answered.",
            "PulsHealth keeps the messages \(business) writes to you, to deliver them. \(business) can’t see whether you read them.",
        ]
    }
}

/// PulsHealth offers a plan here. This app has none.
struct MemberPlanLink: View {
    enum Limit { case types, history }
    let limit: Limit
    var body: some View { EmptyView() }
}

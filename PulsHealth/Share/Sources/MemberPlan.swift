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

    static func tooMany(limit: Int, excess: Int) -> String {
        String(localized: "You can share up to \(limit) types here. Switch \(excess) off to continue.", comment: "Both numbers count types of health data")
    }
    static func uncovered(_ business: String, limit: Int) -> String {
        String(localized: "You can share up to \(limit) types with \(business) now. Switch some off to go on.", comment: "Types of health data; %@ is the name of a business")
    }
    static func notificationQuestion(_ business: String) -> (title: String, detail: String, accept: String) {
        (
            String(localized: "Stay in touch", comment: "Title of the question whether to turn on notifications"),
            String(localized: "Know when \(business) sends you something, or stops getting your data.", comment: "%@ is the name of a business"),
            String(localized: "Turn On Notifications", comment: "Button")
        )
    }
    static func privacyNotes(_ business: String) -> [String] {
        [
            String(localized: "Answers to surveys go straight to \(business)’s server too. PulsHealth only learns that you answered.", comment: "%@ is the name of a business"),
            String(localized: "PulsHealth keeps the messages \(business) writes to you, to deliver them. \(business) can’t see whether you read them.", comment: "Both %@ are the name of the same business"),
        ]
    }
}

/// PulsHealth offers a plan here. This app has none.
struct MemberPlanLink: View {
    enum Limit { case types, history }
    let limit: Limit
    var body: some View { EmptyView() }
}

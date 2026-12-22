import Foundation
import PulsHealthSync

/// The task stays in its draft. Upgrading never exports or applies settings.
enum ProContext: Equatable {
    case plan, exportHistory, syncHistory, dataRequestHistory, oneTimeLinkHistory
    /// How many types there would be, counting each once however many of the
    /// person's servers get it.
    case syncTypes(Int, acrossServers: Bool = false)

    var title: String {
        switch self {
        case .plan: "All your health history. Every data type."
        case .exportHistory: "Export your full history."
        case .syncTypes(let count, acrossServers: false): "Sync all \(count) selected types."
        case .syncTypes(let count, acrossServers: true): "Sync all \(count) types."
        case .syncHistory: "Keep your history in sync."
        case .dataRequestHistory: "Share older history."
        case .oneTimeLinkHistory: "Send older history."
        }
    }

    var explanation: String {
        switch self {
        case .plan: "Go beyond the last 30 days."
        case .exportHistory: "Your export selection is saved. Pro lets you include older Apple Health data."
        case .syncTypes(_, acrossServers: false): "Keep your full selection with unlimited automatic sync types."
        case .syncTypes(let count, acrossServers: true):
            "Your servers would get \(count) types between them. Free includes \(SyncAccessPolicy.free.maximumTypes ?? 0) in all."
        case .syncHistory: "Pro removes the app’s 30-day history limit for automatic sync."
        case .dataRequestHistory: "Pro includes older Apple Health data in one-time exports and Data Requests."
        case .oneTimeLinkHistory: "Pro includes older Apple Health data in the copy you send."
        }
    }

    var returnTitle: String? {
        switch self {
        case .plan: nil
        case .exportHistory: "Return to your export"
        case .syncTypes, .syncHistory: "Return to your sync settings"
        case .dataRequestHistory: "Return to your Data Request"
        case .oneTimeLinkHistory: "Return to the link"
        }
    }
}

/// Presentation facts from verified StoreKit data. Never grants access.
struct ProPlanDetails: Sendable, Equatable {
    enum Renewal: Sendable, Equatable { case unknown, renews, ends, grace }
    let productID: String
    let date: Date?
    let renewal: Renewal
    let isFreeOfferCode: Bool

    var isLifetime: Bool { productID == SubscriptionStore.lifetimeID }
    var name: String {
        if isLifetime { return "Lifetime" }
        return productID == SubscriptionStore.annualID ? "Yearly" : "Monthly"
    }

    var isComplimentary: Bool { isFreeOfferCode && renewal == .ends }

    var status: String {
        if isLifetime { return "Lifetime Pro" }
        if isComplimentary { return "Complimentary Pro" }
        switch renewal {
        case .unknown, .renews: return "Pro is active"
        case .ends: return "Pro · Renewal off"
        case .grace: return "Pro · Billing grace"
        }
    }

    var dateLabel: String {
        switch renewal {
        case .renews: "Renews"
        case .ends: "Access ends"
        case .grace: "Grace period ends"
        case .unknown: "Current period through"
        }
    }

    var explanation: String {
        if isLifetime { return "One-time purchase. All current and future PulsHealth app features are included. PulsHealth server, hosting and other services are separate. If you previously subscribed, manage that subscription in your Apple Account to stop its renewal." }
        if isComplimentary { return "Your complimentary access ends automatically. There is no automatic charge afterward." }
        switch renewal {
        case .unknown: return "Renewal details are currently unavailable. Check your Apple Account to manage this subscription."
        case .renews: return "Manage or cancel your subscription through your Apple Account."
        case .ends: return "Automatic renewal is off. You keep Pro through the end of your current period."
        case .grace: return "Pro remains available during Apple’s billing grace period. Review your payment details in the App Store."
        }
    }
}

struct ProAccessSnapshot: Sendable {
    let hasPro: Bool
    var plan: ProPlanDetails?
}

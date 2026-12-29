import Foundation

/// The task stays in its draft. Upgrading never exports or applies settings.
enum ProContext: Equatable {
    case plan, exportHistory, syncTypes, syncHistory, dataRequestHistory, oneTimeLinkHistory, workoutHistory

    var title: String {
        switch self {
        case .plan: String(localized: "All your health history. Every data type.")
        case .exportHistory: String(localized: "Export your full history.")
        case .syncTypes: String(localized: "Sync unlimited types.")
        case .syncHistory: String(localized: "Keep your history in sync.")
        case .dataRequestHistory: String(localized: "Share older history.")
        case .oneTimeLinkHistory: String(localized: "Send older history.")
        case .workoutHistory: String(localized: "Share older workouts.")
        }
    }

    var explanation: String {
        switch self {
        case .plan: String(localized: "Go beyond the last 30 days.")
        case .exportHistory: String(localized: "Your export selection is saved. Pro lets you include older Apple Health data.")
        case .syncTypes: String(localized: "Choose as many as you like, for all your servers.")
        case .syncHistory: String(localized: "Pro removes the app’s 30-day history limit for automatic sync.")
        case .dataRequestHistory: String(localized: "Pro includes older Apple Health data in one-time exports and Data Requests.")
        case .oneTimeLinkHistory: String(localized: "Pro includes older Apple Health data in the copy you send.")
        case .workoutHistory: String(localized: "Pro lets you share workouts from more than 30 days ago.")
        }
    }

    var returnTitle: String? {
        switch self {
        case .plan: nil
        case .exportHistory: String(localized: "Return to your export")
        case .syncTypes, .syncHistory: String(localized: "Return to your sync settings")
        case .dataRequestHistory: String(localized: "Return to your Data Request")
        case .oneTimeLinkHistory: String(localized: "Return to the link")
        case .workoutHistory: String(localized: "Return to the workout")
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
        if isLifetime { return String(localized: "Lifetime", comment: "Name of the plan that is paid once") }
        return productID == SubscriptionStore.annualID ? String(localized: LocalizedStringResource("plan.yearly", defaultValue: "Yearly", comment: "Name of the plan paid by the year")) : String(localized: LocalizedStringResource("plan.monthly", defaultValue: "Monthly", comment: "Name of the plan paid by the month"))
    }

    var isComplimentary: Bool { isFreeOfferCode && renewal == .ends }

    var status: String {
        if isLifetime { return String(localized: "Lifetime Pro", comment: "Status of the plan that is paid once") }
        if isComplimentary { return String(localized: "Complimentary Pro", comment: "Pro, given for free") }
        switch renewal {
        case .unknown, .renews: return String(localized: "Pro is active")
        case .ends: return String(localized: "Pro · Renewal off", comment: "Status of the plan")
        case .grace: return String(localized: "Pro · Billing grace", comment: "Status: a payment failed, and Apple keeps the plan going while it tries again")
        }
    }

    var dateLabel: String {
        switch renewal {
        case .renews: String(localized: "Renews", comment: "Label before a date")
        case .ends: String(localized: "Access ends", comment: "Label before a date")
        case .grace: String(localized: "Grace period ends", comment: "Label before a date")
        case .unknown: String(localized: "Current period through", comment: "Label before a date")
        }
    }

    var explanation: String {
        if isLifetime { return String(localized: "One-time purchase. All current and future PulsHealth app features are included. PulsHealth server, hosting and other services are separate. If you previously subscribed, manage that subscription in your Apple Account to stop its renewal.") }
        if isComplimentary { return String(localized: "Your complimentary access ends automatically. There is no automatic charge afterward.") }
        switch renewal {
        case .unknown: return String(localized: "Renewal details are currently unavailable. Check your Apple Account to manage this subscription.")
        case .renews: return String(localized: "Manage or cancel your subscription through your Apple Account.")
        case .ends: return String(localized: "Automatic renewal is off. You keep Pro through the end of your current period.")
        case .grace: return String(localized: "Pro remains available during Apple’s billing grace period. Review your payment details in the App Store.")
        }
    }
}

struct ProAccessSnapshot: Sendable {
    let hasPro: Bool
    var plan: ProPlanDetails?
}

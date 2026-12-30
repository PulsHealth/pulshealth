import AppIntents
import SwiftUI
import PulsHealthSync
import UserNotifications

@main
struct PulsHealthApp: App {
    @State private var model: AppModel
    @UIApplicationDelegateAdaptor private var shortcuts: ShortcutDelegate
    /// iOS holds its delegate weakly.
    private let reminderTaps: ReminderTaps
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // A hosted unit-test process must install SKTestSession before the
        // first StoreKit request. Keep its unrelated root model deterministic;
        // subscription tests construct their own real store after that setup.
        let subscriptions: SubscriptionStore
        #if DEBUG
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            subscriptions = SubscriptionStore(entitlementReader: { false })
        } else {
            subscriptions = SubscriptionStore()
        }
        #else
        subscriptions = SubscriptionStore()
        #endif
        let engine = HealthSyncEngine(accessPolicy: { await subscriptions.currentPolicy(forServer: ServerModel.firstID) })
        let model = AppModel(engine: engine, subscriptions: subscriptions)
        _model = State(initialValue: model)
        // For the Shortcuts actions, which iOS may start the app for.
        AppDependencyManager.shared.add(dependency: model)
        reminderTaps = ReminderTaps { membership in
            if let membership { model.memberships.connectionToOpen = membership }
            else { model.sharing.returnToConnections = UUID() }
        }
        UNUserNotificationCenter.current().delegate = reminderTaps
        SavedExportShortcuts.open = { [weak model] id in model?.openSavedExport(id) }
        // Must happen before app launch finishes so iOS can deliver
        // background task launches.
        model.scheduler.register()
        if #available(iOS 26.0, *) {
            // Lets a user-initiated backfill keep running with system progress UI
            // after the app is backgrounded.
            model.scheduler.registerContinuedBackfill()
        }
        // Start the engine from launch, not from the root view: when HealthKit
        // relaunches the app in the background for a delivery (after a jetsam
        // or reboot) no scene connects, RootView never appears, and its `.task`
        // never runs — so the observer query the delivery is meant for would not
        // exist in the launched process and the wake would be wasted. `start()`
        // is idempotent, so the view's `.task` stays as the foreground path.
        Task { await model.start(); await model.sharing.start() }
        Task { await model.memberships.start() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .inAppLanguage()
                .task { await model.start() }
                // `puls://pair?…` — a tapped link, or the server's QR code read
                // by the iOS Camera app. Untrusted by definition: the model
                // only ever turns it into a prompt (`handleIncomingURL`).
                .onOpenURL { model.handleIncomingURL($0) }
                // A web address can also arrive as a plain web activity, which
                // `onOpenURL` never hears of: the app would open and show nothing.
                // SwiftUI calls one of the two for a link, not both.
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { model.handleIncomingURL(url) }
                }
        }
        .onChange(of: scenePhase, initial: true) { previous, phase in
            switch phase {
            case .active:
                model.reviews.beginSession()
                let catchup = model.reviews.beginForegroundSync()
                let reminderCameDue = model.reminders.cameDue
                // Catch up whenever the user opens the app — the most reliable
                // sync trigger on iOS. Review requests wait for it to settle.
                Task {
                    await model.reminders.refreshStatus()
                    await model.syncNow(trigger: "foreground")
                    if reminderCameDue { model.reminders.offerMore() }
                    await model.sharing.catchUp()
                    await model.memberships.catchUp()
                    model.reviews.finishForegroundSync(catchup)
                }
            case .background:
                model.reviews.endSession()
                guard previous != phase else { return }
                Task {
                    await model.ensureBackgroundCatchupScheduled()
                    await model.persistNow()
                }
            default:
                break
            }
        }
    }
}

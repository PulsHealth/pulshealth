import AppIntents
import PulsHealthSync
import SwiftUI
import UserNotifications

@main
struct PulsHealthShareApp: App {
    @State private var model: AppModel
    /// iOS holds its delegate weakly.
    private let taps: ReminderTaps
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let model = AppModel()
        _model = State(initialValue: model)
        // For the Shortcuts actions, which iOS may start the app for.
        AppDependencyManager.shared.add(dependency: model)
        taps = ReminderTaps(
            open: { id in if let id { model.selectedID = id } },
            answer: { option, info in await model.answer(option, info: info) })
        UNUserNotificationCenter.current().delegate = taps
        // Before launch ends, or iOS can't start the app for it.
        model.scheduler.register()
        if #available(iOS 26.0, *) { model.scheduler.registerContinuedBackfill() }
        // Not from a view: HealthKit starts the app in the background, where no
        // view appears, for the observers that this registers.
        Task { await model.start() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .inAppLanguage()
                .onOpenURL { url in Task { await model.open(url) } }
                // A web address can also arrive as a plain web activity, which
                // `onOpenURL` never hears of: the app would open and show nothing.
                // SwiftUI calls one of the two for a link, not both.
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { Task { await model.open(url) } }
                }
                .task(id: scenePhase) { if scenePhase == .active { await model.memberships.watchInboxes() } }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active:
                Task {
                    await model.reminders.refreshStatus()
                    await model.memberships.catchUp()
                }
            case .background:
                Task { await model.ensureBackgroundCatchUp() }
            default: break
            }
        }
    }
}

import Foundation
import Observation
import PulsHealthSync
@preconcurrency import UserNotifications

/// The person's own choice, for their own servers. A business sets its own.
struct ReminderSettings: Codable, Equatable {
    static let choices = [3, 7, 14]
    var isOn = true
    var days = 7
    var repeatsWeekly = false

    var policy: ReminderPolicy { isOn ? ReminderPolicy(afterDays: days, repeatDays: repeatsWeekly ? 7 : nil) : .off }
}

/// What the model needs of iOS, so that tests need none of it.
@MainActor
protocol ReminderCenter: AnyObject {
    func status() async -> UNAuthorizationStatus
    /// Quietly: no question, and only Notification Center shows them.
    func authorize(quietly: Bool) async
    /// Takes the earlier reminders back and sets these. Those on screen go too,
    /// unless what they say is still true.
    func replace(with notices: [ReminderNotice], keepingShown: Bool) async
}

/// Tells the person when a connection has had no data for a while.
@MainActor @Observable
final class ReminderModel {
    private(set) var status = UNAuthorizationStatus.notDetermined
    var settings: ReminderSettings {
        didSet {
            guard settings != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(settings), forKey: Key.settings)
            schedule()
        }
    }
    /// Memberships the person wants no reminders for.
    private(set) var muted: Set<UUID>
    /// Asks, after a reminder brought the person back, whether to go on.
    var offersMore = false

    @ObservationIgnored private let center: any ReminderCenter
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    /// Nil until read. Until both are known nothing is set, or a launch would
    /// take back the reminders of whatever has not been read yet.
    @ObservationIgnored private var servers: [ReminderSource]?
    @ObservationIgnored private var memberships: [ReminderSource]?
    @ObservationIgnored private var scheduled: (notices: [ReminderNotice], isOverdue: Bool)?
    @ObservationIgnored private(set) var work: Task<Void, Never>?

    private enum Key {
        static let settings = "reminders.settings"
        static let muted = "reminders.muted"
        static let due = "reminders.due"
        static let asked = "reminders.asked"
    }

    init(center: any ReminderCenter, defaults: UserDefaults = .standard, now: @escaping () -> Date = { Date() }) {
        self.center = center
        self.defaults = defaults
        self.now = now
        settings = defaults.data(forKey: Key.settings)
            .flatMap { try? JSONDecoder().decode(ReminderSettings.self, from: $0) } ?? ReminderSettings()
        muted = Set((defaults.stringArray(forKey: Key.muted) ?? []).compactMap(UUID.init(uuidString:)))
    }

    // MARK: - What is connected

    func update(servers: [ReminderSource]) {
        self.servers = servers
        schedule()
    }

    func update(memberships: [ReminderSource]) {
        self.memberships = memberships
        schedule()
    }

    func setMuted(_ isMuted: Bool, _ id: UUID) {
        if isMuted { muted.insert(id) } else { muted.remove(id) }
        defaults.set(muted.map(\.uuidString), forKey: Key.muted)
        schedule()
    }

    private func schedule() {
        guard let servers, let memberships else { return }
        let own = servers.map { source in
            var source = source
            source.policy = settings.policy
            return source
        }
        let sources = own + memberships.filter { !muted.contains($0.id) }
        let notices = ReminderPlan.notices(for: sources, now: now())
        // iOS may start the app while nothing works yet. What a reminder says
        // is true until then, and it would not come a second time.
        let isOverdue = ReminderPlan.isOverdue(sources, now: now())
        // Most syncs change nothing here: the date only moves once a day.
        guard scheduled.map({ $0 != (notices, isOverdue) }) ?? true else { return }
        scheduled = (notices, isOverdue)
        let due = ReminderPlan.notices(for: own, now: now()).first?.date
        if let due { defaults.set(due, forKey: Key.due) } else if settings.isOn == false { defaults.removeObject(forKey: Key.due) }
        let previous = work
        work = Task { [center] in
            await previous?.value
            if !notices.isEmpty, await center.status() == .notDetermined { await center.authorize(quietly: true) }
            await center.replace(with: notices, keepingShown: isOverdue)
            status = await center.status()
        }
    }

    // MARK: - Asking

    func refreshStatus() async { status = await center.status() }

    /// The iPhone's own question. It asks once, ever; after a No, only the
    /// Settings app can change the answer.
    func allowAlerts() async {
        await center.authorize(quietly: false)
        status = await center.status()
    }

    /// Whether a reminder of the person's own servers came due while they were
    /// away. Asked before the sync that sets the next one.
    var cameDue: Bool { (defaults.object(forKey: Key.due) as? Date).map { $0 <= now() } ?? false }

    /// The one question after coming back, asked once ever.
    func offerMore() {
        guard settings.isOn, !settings.repeatsWeekly, status != .denied, !defaults.bool(forKey: Key.asked) else { return }
        defaults.set(true, forKey: Key.asked)
        offersMore = true
    }

    func acceptMore() async {
        offersMore = false
        settings.days = min(settings.days, 3)
        settings.repeatsWeekly = true
        await allowAlerts()
    }

    /// Whether joining should ask first: this business wants reminders, and
    /// this iPhone would show them quietly or not at all.
    func shouldAsk(for policy: ReminderPolicy) -> Bool { policy != .off && status != .authorized }
}

// MARK: - iOS

final class SystemReminderCenter: ReminderCenter {
    private static let prefix = "reminder."
    private var center: UNUserNotificationCenter { .current() }

    func status() async -> UNAuthorizationStatus { await center.notificationSettings().authorizationStatus }

    func authorize(quietly: Bool) async {
        _ = try? await center.requestAuthorization(options: quietly ? [.alert, .sound, .provisional] : [.alert, .sound])
    }

    func replace(with notices: [ReminderNotice], keepingShown: Bool) async {
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        if !keepingShown {
            let shown = await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix(Self.prefix) }
            center.removeDeliveredNotifications(withIdentifiers: shown)
        }
        for (index, notice) in notices.enumerated() {
            let content = UNMutableNotificationContent()
            content.title = notice.title
            content.body = notice.body
            content.sound = .default
            if let id = notice.connection, notice.isMembership { content.userInfo = ["membership": id.uuidString] }
            let date = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: notice.date)
            try? await center.add(UNNotificationRequest(
                identifier: "\(Self.prefix)\(index)", content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: false)))
        }
    }
}

/// What a tap on a reminder opens. Set before launch ends, or iOS drops the tap
/// that started the app. iOS calls it, and must be answered, on the main thread.
@MainActor
final class ReminderTaps: NSObject, @preconcurrency UNUserNotificationCenterDelegate {
    private let open: (UUID?) -> Void
    /// Takes the answer tapped on a notification, and what the notification keeps.
    private let answer: ((String, [String: String]) async -> Void)?

    init(open: @escaping (UUID?) -> Void, answer: ((String, [String: String]) async -> Void)? = nil) {
        self.open = open
        self.answer = answer
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo as? [String: String] ?? [:]
        let action = response.actionIdentifier
        if let answer, action != UNNotificationDefaultActionIdentifier {
            // iOS may stop the app once it hears that this is done.
            Task {
                await answer(action, info)
                completionHandler()
            }
            return
        }
        open(info["membership"].flatMap(UUID.init(uuidString:)))
        completionHandler()
    }

    /// The app is open, so it is catching up already.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([])
    }
}

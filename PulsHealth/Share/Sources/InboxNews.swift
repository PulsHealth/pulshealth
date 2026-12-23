import Foundation
import PulsHealthSync
@preconcurrency import UserNotifications

/// A notification about something a business sent. It never says what: a locked
/// screen is for everyone, and a survey's title can give a condition away.
struct News: Equatable {
    /// The same for the same thing, so that nothing is announced twice.
    var id: String
    var connection: UUID
    var title: String
    var body: String
    /// Nil for now.
    var date: Date?
}

/// Which notifications there should be, from what the connections hold.
enum InboxNewsPlan {
    /// iOS keeps 64 pending notifications for an app, and reminders take up to 40.
    static let limit = 20

    static func news(for connections: [MemberRecord], now: Date = Date(), timeZone: TimeZone = .current) -> [News] {
        var due: [News] = [], coming: [News] = []
        for record in connections where !record.isOver {
            // A study is not named, as in the reminders.
            let title = record.invitation.collection.ethicsRef == nil ? record.business : "Your study"
            func news(_ id: String, _ body: String, _ date: Date? = nil) -> News {
                News(id: "\(record.id) \(id)", connection: record.id, title: title, body: body, date: date)
            }
            if let message = record.unreadMessages.first {
                due.append(news("message \(message.id)", "You have a new message."))
            }
            if let request = record.openRequest {
                due.append(news("request \(request.id)", "You’re asked to share something more."))
            }
            for round in record.openRounds(at: now, timeZone: timeZone) where round.survey.isSupported {
                due.append(news("round \(round.id)", "You have questions to answer."))
                if let again = round.survey.remindedAt, again > round.opensAt {
                    due.append(news(
                        "again \(round.id) \(Int(again.timeIntervalSince1970))", "Your answers are still missing."))
                }
            }
            for round in record.comingRounds(after: now, timeZone: timeZone) where round.survey.isSupported {
                coming.append(news("round \(round.id)", "You have questions to answer.", round.opensAt))
            }
        }
        return due + coming.sorted { $0.date! < $1.date! }.prefix(limit)
    }
}

@MainActor
protocol NewsCenter: AnyObject {
    func show(_ news: [News]) async
    /// Takes the earlier coming ones back and sets these.
    func replaceComing(with news: [News]) async
}

/// Tells the person that a business sent something, once for each thing. There
/// is no push: the app hears of it when it next sends data, which iOS starts it
/// for, and a survey's coming rounds are set ahead of time.
@MainActor
final class InboxNews {
    private let center: any NewsCenter
    private let defaults: UserDefaults
    private var coming: [News]?
    private(set) var work: Task<Void, Never>?
    private static let key = "news.told"

    init(center: any NewsCenter, defaults: UserDefaults = .standard) {
        self.center = center
        self.defaults = defaults
    }

    /// - Parameter isActive: the app is open, and shows it all itself.
    func update(_ connections: [MemberRecord], isActive: Bool, now: Date = Date()) {
        let news = InboxNewsPlan.news(for: connections, now: now)
        let due = news.filter { $0.date == nil }, coming = news.filter { $0.date != nil }
        let told = Set(defaults.stringArray(forKey: Self.key) ?? [])
        let new = due.filter { !told.contains($0.id) }
        // Told also means set for later, or its own opening would come twice.
        // What the inbox no longer holds is forgotten.
        defaults.set(news.map(\.id).sorted(), forKey: Self.key)
        let replaces = coming != self.coming
        self.coming = coming
        guard replaces || (!new.isEmpty && !isActive) else { return }
        let previous = work
        work = Task { [center] in
            await previous?.value
            if replaces { await center.replaceComing(with: coming) }
            if !isActive, !new.isEmpty { await center.show(new) }
        }
    }
}

final class SystemNewsCenter: NewsCenter {
    private static let prefix = "news."
    private var center: UNUserNotificationCenter { .current() }

    func show(_ news: [News]) async {
        for item in news { await add(item, trigger: nil) }
    }

    func replaceComing(with news: [News]) async {
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        for item in news {
            guard let date = item.date else { continue }
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            await add(item, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
        }
    }

    private func add(_ item: News, trigger: UNNotificationTrigger?) async {
        let content = UNMutableNotificationContent()
        content.title = item.title
        content.body = item.body
        content.sound = .default
        // What a tap opens (`ReminderTaps`).
        content.userInfo = ["membership": item.connection.uuidString]
        try? await center.add(UNNotificationRequest(identifier: Self.prefix + item.id, content: content, trigger: trigger))
    }
}

import Foundation
import PulsHealthSync
@preconcurrency import UserNotifications

/// A notification about something a business sent. It never says what: a locked
/// screen is for everyone, and a survey's title can give a condition away. Only
/// a question that the business allows there is shown, with its answers.
struct News: Equatable {
    /// What a tapped answer belongs to (`AppModel.answer`).
    struct Question: Equatable {
        var survey: String
        var round: String
        var about: SurveyOccasion?
        var options: [String]
        /// The options as the buttons show them.
        var titles: [String]
    }

    /// The same for the same thing, so that nothing is announced twice.
    var id: String
    var connection: UUID
    var title: String
    var body: String
    /// Nil for now.
    var date: Date?
    var question: Question?
}

/// Which notifications there should be, from what the connections hold.
enum InboxNewsPlan {
    /// iOS keeps 64 pending notifications for an app, and reminders take up to 40.
    static let limit = 20

    static func news(for connections: [MemberRecord], now: Date = Date(), timeZone: TimeZone = .current) -> [News] {
        var due: [News] = [], coming: [News] = []
        for record in connections where !record.isOver {
            // A study is not named, as in the reminders.
            let title = record.invitation.collection.ethicsRef == nil ? record.business : String(localized: "Your study", comment: "Title of a notification: a study the person takes part in")
            func news(_ id: String, _ body: String, _ date: Date? = nil) -> News {
                News(id: "\(record.id) \(id)", connection: record.id, title: title, body: body, date: date)
            }
            func asking(_ round: SurveyRound, _ date: Date? = nil) -> News {
                var item = news("round \(round.id)", String(localized: "You have questions to answer.", comment: "Notification"), date)
                if round.survey.lockScreen == true, let options = round.survey.quickOptions {
                    item.body = round.survey.questions[0].text
                    item.question = .init(survey: round.survey.id, round: round.name, about: round.about, options: options,
                        titles: options.map(round.survey.questions[0].title))
                }
                return item
            }
            if let message = record.unreadMessages.first {
                due.append(news("message \(message.id)", String(localized: "You have a new message.", comment: "Notification")))
            }
            if let request = record.openRequest {
                due.append(news("request \(request.id)", String(localized: "You’re asked to share something more.", comment: "Notification: a business asks for more health data")))
            }
            for round in record.openRounds(at: now, timeZone: timeZone) where round.survey.isSupported {
                due.append(asking(round))
                if let again = round.survey.remindedAt, again > round.opensAt {
                    due.append(news(
                        "again \(round.id) \(Int(again.timeIntervalSince1970))", String(localized: "Your answers are still missing.", comment: "Notification: a survey was not answered yet")))
                }
            }
            for round in record.comingRounds(after: now, timeZone: timeZone) where round.survey.isSupported {
                coming.append(asking(round, round.opensAt))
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
        var info = ["membership": item.connection.uuidString]
        if let question = item.question {
            info["survey"] = question.survey
            info["round"] = question.round
            info["about"] = question.about.flatMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) }
            content.categoryIdentifier = await category(for: question)
        }
        content.userInfo = info
        try? await center.add(UNNotificationRequest(identifier: Self.prefix + item.id, content: content, trigger: trigger))
    }

    /// The answers as buttons, which work while the iPhone is locked. One
    /// category for each set of answers, so that a notification that is already
    /// there keeps its own.
    private func category(for question: News.Question) async -> String {
        let options = question.options, titles = question.titles
        // The same answers in another language are another set.
        let id = (["answers " + options.joined(separator: "|")] + (titles == options ? [] : [titles.joined(separator: "|")]))
            .joined(separator: " ")
        var categories = await center.notificationCategories()
        guard !categories.contains(where: { $0.identifier == id }) else { return id }
        categories.insert(UNNotificationCategory(
            identifier: id, actions: zip(options, titles).map { UNNotificationAction(identifier: $0, title: $1) }, intentIdentifiers: []))
        center.setNotificationCategories(categories)
        // iOS has them once it answers.
        _ = await center.notificationCategories()
        return id
    }
}

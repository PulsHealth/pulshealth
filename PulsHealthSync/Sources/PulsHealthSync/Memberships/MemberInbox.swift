import Foundation

/// What a business sent to one person: messages, surveys and at most one
/// request for more data (`docs/business.md`, "The inbox").
public struct MemberInbox: Codable, Sendable, Equatable {
    public struct Message: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var text: String
        public var sentAt: Date
    }

    /// Items the business would like on top of what was agreed to.
    public struct Request: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var note: String?
        public var items: [MemberInvitation.Item]
        /// `enhanced` when workouts are asked for with their details.
        public var workouts: [String]?
    }

    public var inboxAt: Date?
    /// Newest first.
    public var messages: [Message]
    public var request: Request?
    public var surveys: [MemberSurvey]
}

public struct MemberSurvey: Codable, Sendable, Equatable, Identifiable {
    public struct Question: Codable, Sendable, Equatable, Identifiable {
        public enum Kind: String, Sendable { case scale, text, number, choice, yesno }

        public var id: String
        /// As the server wrote it: a later one may have kinds this app lacks.
        public var kind: String
        public var text: String
        public var help: String?
        public var required: Bool
        public var min: Double?
        public var max: Double?
        public var minLabel: String?
        public var maxLabel: String?
        public var unit: String?
        public var options: [String]?
        public var multiple: Bool?

        /// The numbers of a scale, never more than fit a screen.
        public var scale: ClosedRange<Int> {
            let low = min ?? 1, high = max ?? 10
            guard low < high, high - low <= 20, abs(low) <= 1_000 else { return 1...10 }
            return Int(low)...Int(high)
        }
    }

    /// One time it is asked, as the server lists it. The times have no zone:
    /// they are this iPhone's, wherever it is.
    public struct Round: Codable, Sendable, Equatable {
        /// Its name, sent back as it is.
        public var round: String
        /// `2026-12-25T17:00`
        public var opens: String
        /// The last day, `2026-12-27`.
        public var due: String
        public var answeredAt: Date?
    }

    public var id: String
    public var title: String
    public var questions: [Question]
    /// "Every Friday"
    public var repeats: String?
    /// Oldest first: those answered lately, the open ones and the next weeks'.
    public var rounds: [Round]
    /// When the business last asked again.
    public var remindedAt: Date?
    /// Set for one that has no dates of its own, and then no rounds.
    public var when: When?
    /// The business lets a locked iPhone show the question and take the answer.
    public var lockScreen: Bool?

    /// False when a question is of a kind that this version can't ask.
    public var isSupported: Bool {
        !questions.isEmpty && questions.allSatisfy { question in
            guard let kind = Question.Kind(rawValue: question.kind) else { return false }
            return kind != .choice || question.options?.isEmpty == false
        }
    }
}

/// A round of a survey, at this iPhone's own time.
public struct SurveyRound: Sendable, Equatable, Identifiable {
    public let survey: MemberSurvey
    public let name: String
    public let opensAt: Date
    /// The end of its last day.
    public let closesAt: Date
    public let answeredAt: Date?
    /// What happened, when that is why it is asked.
    public let about: SurveyOccasion?

    public var id: String { "\(survey.id) \(name)" }

    /// Nil for times that are none.
    init?(_ survey: MemberSurvey, _ round: MemberSurvey.Round, timeZone: TimeZone) {
        // Always Gregorian, whichever calendar the iPhone shows.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        func date(_ text: String) -> Date? {
            let parts = text.split(whereSeparator: { "-T:".contains($0) }).compactMap { Int($0) }
            guard parts.count >= 3 else { return nil }
            return calendar.date(from: DateComponents(
                year: parts[0], month: parts[1], day: parts[2],
                hour: parts.count > 3 ? parts[3] : 0, minute: parts.count > 4 ? parts[4] : 0))
        }
        guard let opens = date(round.opens), let due = date(round.due),
              let closes = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: due)) else { return nil }
        self.survey = survey
        name = round.round
        opensAt = opens
        closesAt = closes
        answeredAt = round.answeredAt
        about = nil
    }

    init(_ survey: MemberSurvey, _ event: SurveyEvent) {
        self.survey = survey
        name = event.round
        opensAt = event.opensAt
        closesAt = event.closesAt
        answeredAt = nil
        about = event.about
    }

    /// A new entry on a card that can be filled in at any time.
    public init(logging survey: MemberSurvey, at now: Date = Date()) {
        self.survey = survey
        name = "log-\(UUID().uuidString)"
        opensAt = now
        closesAt = .distantFuture
        answeredAt = nil
        about = SurveyOccasion(.anytime)
    }
}

/// The answers of one round, as they go to the business's own server.
public struct SurveyAnswers: Codable, Sendable, Equatable, Identifiable {
    public enum Value: Codable, Sendable, Equatable {
        case number(Double)
        case text(String)
        case yes(Bool)
        case choices([String])

        public init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            // Bool first: a number is never read as one, but not the reverse.
            if let yes = try? value.decode(Bool.self) { self = .yes(yes) }
            else if let number = try? value.decode(Double.self) { self = .number(number) }
            else if let text = try? value.decode(String.self) { self = .text(text) }
            else { self = .choices(try value.decode([String].self)) }
        }

        public func encode(to encoder: Encoder) throws {
            var value = encoder.singleValueContainer()
            switch self {
            case .number(let number): try value.encode(number)
            case .text(let text): try value.encode(text)
            case .yes(let yes): try value.encode(yes)
            case .choices(let choices): try value.encode(choices)
            }
        }
    }

    public struct Answer: Codable, Sendable, Equatable {
        public var id: String
        public var text: String
        public var kind: String
        public var value: Value

        public init(_ question: MemberSurvey.Question, _ value: Value) {
            id = question.id
            text = question.text
            kind = question.kind
            self.value = value
        }
    }

    public var id = UUID()
    public var survey: String
    public var title: String
    public var round: String
    /// The name or code the person joined with.
    public var person: String
    public var answeredAt: Date
    public var answers: [Answer]
    /// Only for a survey without dates of its own.
    public var about: SurveyOccasion?

    public init(_ round: SurveyRound, person: String, answers: [Answer], answeredAt: Date = Date()) {
        survey = round.survey.id
        title = round.survey.title
        self.round = round.name
        self.person = person
        self.answeredAt = answeredAt
        self.answers = answers
        about = round.about
    }

    /// From what a notification kept, when an answer is tapped on it.
    public init(
        _ survey: MemberSurvey, round: String, about: SurveyOccasion?, person: String, answers: [Answer],
        answeredAt: Date = Date()
    ) {
        self.survey = survey.id
        title = survey.title
        self.round = round
        self.person = person
        self.answeredAt = answeredAt
        self.answers = answers
        self.about = about
    }
}

/// Answers on their way: first to the business's server, then PulsHealth hears
/// that there are some. Not of those about something that happened: that would
/// tell it of a short night. Kept until all is done.
struct OutgoingAnswers: Codable, Sendable, Equatable {
    var answers: SurveyAnswers
    var isDelivered = false
}

/// A round that was answered. The answers themselves are not kept.
public struct AnsweredRound: Codable, Sendable, Equatable, Identifiable {
    public var survey: String
    public var title: String
    public var round: String
    public var answeredAt: Date
    public var id: String { "\(survey) \(round)" }
}

extension MemberRecord {
    public var messages: [MemberInbox.Message] { inbox?.messages ?? [] }

    public var unreadMessages: [MemberInbox.Message] {
        messages.filter { $0.sentAt > readThrough ?? .distantPast }
    }

    /// A request for items that this iPhone has and does not share yet.
    public var openRequest: MemberInbox.Request? {
        guard !isOver, var request = inbox?.request else { return nil }
        request.items.removeAll { !$0.isAvailable || connection.agreed.contains($0.key) }
        return request.items.isEmpty ? nil : request
    }

    private func rounds(_ timeZone: TimeZone) -> [[SurveyRound]] {
        guard !isOver else { return [] }
        return (inbox?.surveys ?? []).map { survey in
            guard survey.when == nil else {
                return (events ?? []).filter { $0.survey == survey.id }.map { SurveyRound(survey, $0) }
            }
            return survey.rounds.compactMap { SurveyRound(survey, $0, timeZone: timeZone) }
        }
    }

    private func isAnswered(_ round: SurveyRound) -> Bool {
        round.answeredAt != nil || hasAnswered(round.survey.id, round: round.name)
    }

    public func hasAnswered(_ survey: String, round: String) -> Bool {
        answeredRounds?.contains { $0.survey == survey && $0.round == round } == true
            || outgoing?.contains { $0.answers.survey == survey && $0.answers.round == round } == true
    }

    /// What there is to answer, soonest due first. Of one survey only the
    /// latest round: an earlier one that is still open would ask the same.
    public func openRounds(at now: Date = Date(), timeZone: TimeZone = .current) -> [SurveyRound] {
        rounds(timeZone).compactMap { rounds in
            rounds.filter { $0.opensAt <= now && now < $0.closesAt }.max { $0.opensAt < $1.opensAt }
        }
        .filter { !isAnswered($0) }
        .sorted { $0.closesAt < $1.closesAt }
    }

    /// Those not open yet, soonest first.
    public func comingRounds(after now: Date = Date(), timeZone: TimeZone = .current) -> [SurveyRound] {
        rounds(timeZone).joined().filter { $0.opensAt > now && !isAnswered($0) }.sorted { $0.opensAt < $1.opensAt }
    }

    /// Newest first.
    public var doneRounds: [AnsweredRound] {
        var done = (outgoing ?? []).map(\.answers).map {
            AnsweredRound(survey: $0.survey, title: $0.title, round: $0.round, answeredAt: $0.answeredAt)
        }
        for round in answeredRounds ?? [] where !done.contains(where: { $0.id == round.id }) { done.append(round) }
        for survey in inbox?.surveys ?? [] {
            for past in survey.rounds where past.answeredAt != nil {
                let round = AnsweredRound(
                    survey: survey.id, title: survey.title, round: past.round, answeredAt: past.answeredAt ?? .distantPast)
                if !done.contains(where: { $0.id == round.id }) { done.append(round) }
            }
        }
        return done.sorted { $0.answeredAt > $1.answeredAt }
    }

    /// Whether answers wait for the business's server.
    public var hasUnsentAnswers: Bool { outgoing?.contains { !$0.isDelivered } == true }
}

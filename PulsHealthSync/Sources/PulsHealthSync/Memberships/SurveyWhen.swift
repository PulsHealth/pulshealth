import Foundation
import HealthKit

extension MemberSurvey {
    /// When a business asks something that has no dates of its own: after
    /// something happened, or whenever the person likes.
    public struct When: Codable, Sendable, Equatable {
        public enum Kind: String, Sendable { case workout, shortSleep, noWorkout, reading, anytime }

        /// As the server wrote it: a later one may have kinds this app lacks.
        public var kind: String
        /// Asked when a night was shorter.
        public var hours: Double?
        /// Asked when the last workout is this long ago.
        public var days: Int?
        /// Asked when there is a new reading of this type.
        public var type: String?
        /// Only these workouts, by the names they are sent with. None is all.
        public var activities: [String]?
        /// Only workouts of at least this long.
        public var minutes: Double?

        /// What Health is asked for.
        var source: String? {
            switch Kind(rawValue: kind) {
            case .workout, .noWorkout: HealthTypeCatalog.workoutIdentifier
            case .shortSleep: Self.sleep
            case .reading: type
            case .anytime, nil: nil
            }
        }

        static let sleep = HKCategoryTypeIdentifier.sleepAnalysis.rawValue
    }

    var isAnytime: Bool { when?.kind == When.Kind.anytime.rawValue }
}

/// What the answers are about. It goes to the business's server with them.
public struct SurveyOccasion: Codable, Sendable, Equatable {
    public var kind: String
    public var start: Date?
    public var end: Date?
    /// The reading's, under the ID that the business's server has it.
    public var id: UUID?
    /// A workout's kind, "running".
    public var name: String?

    init(_ kind: MemberSurvey.When.Kind, start: Date? = nil, end: Date? = nil, id: UUID? = nil, name: String? = nil) {
        self.kind = kind.rawValue
        self.start = start
        self.end = end
        self.id = id
        self.name = name
    }
}

/// Something happened that a survey waits for.
struct SurveyEvent: Codable, Sendable, Equatable {
    var survey: String
    /// The same for the same event, so that it is asked about once.
    var round: String
    var opensAt: Date
    var closesAt: Date
    var about: SurveyOccasion
}

/// What Health has of the last days, as far as the surveys need it.
public struct RecentHealth: Sendable {
    public struct Reading: Sendable {
        public var id: UUID
        public var start: Date
        public var end: Date
        /// A workout's kind.
        public var name: String?

        public init(id: UUID = UUID(), start: Date, end: Date, name: String? = nil) {
            self.id = id
            self.start = start
            self.end = end
            self.name = name
        }
    }

    /// Those of the last 90 days, newest first.
    public var workouts: [Reading] = []
    /// The longest sleep that ended on the latest day with any.
    public var night: SleepNight?
    /// The newest one of each type.
    public var readings: [String: Reading] = [:]

    public init() {}

    /// Nil when Health can't be read now: nothing is known then, not even that
    /// nothing happened.
    static func read(for whens: [MemberSurvey.When], now: Date = Date()) async -> RecentHealth? {
        let explorer = HealthExplorer()
        let sources = Set(whens.compactMap(\.source))
        var recent = RecentHealth()
        do {
            if sources.contains(HealthTypeCatalog.workoutIdentifier) {
                recent.workouts = try await explorer.readings(
                    HKWorkoutType.workoutType(), as: HKWorkout.self, from: now.addingTimeInterval(-90 * 86_400), to: now)
                    .map { Reading(id: $0.uuid, start: $0.startDate, end: $0.endDate, name: $0.workoutActivityType.pulsName) }
                    .sorted { $0.end > $1.end }
            }
            if sources.contains(MemberSurvey.When.sleep) {
                let nights = try await explorer.sleepNights(from: now.addingTimeInterval(-86_400), to: now)
                recent.night = nights.max { ($0.day, $0.asleep) < ($1.day, $1.asleep) }
            }
            for type in Set(whens.filter { $0.kind == MemberSurvey.When.Kind.reading.rawValue }.compactMap(\.type)) {
                guard let sample = HealthTypeCatalog.descriptor(for: type)?.sampleType else { continue }
                let newest = try await explorer.readings(
                    sample, as: HKSample.self, from: now.addingTimeInterval(-2 * 86_400), to: now).last
                recent.readings[type] = newest.map { Reading(id: $0.uuid, start: $0.startDate, end: $0.endDate) }
            }
        } catch { return nil }
        return recent
    }
}

extension MemberRecord {
    /// Surveys the person can fill in whenever they like.
    public var logCards: [MemberSurvey] {
        isOver ? [] : (inbox?.surveys ?? []).filter { $0.isAnytime && $0.isSupported }
    }

    /// What the surveys wait for, of what the person shares as single readings.
    /// A total a day says nothing about when, and a question would.
    var awaited: [MemberSurvey.When] {
        let shared = selection.rawTypes
        return (inbox?.surveys ?? []).filter(\.isSupported).compactMap(\.when).filter { when in
            when.source.map(shared.contains) ?? false
        }
    }

    /// Notes what there is to ask about. Of each survey only the latest event:
    /// an earlier one would ask the same.
    mutating func notice(_ recent: RecentHealth, at now: Date = Date(), calendar: Calendar = .current) {
        let awaited = awaited
        // The day of joining counts: a workout an hour before is still fresh.
        let start = calendar.startOfDay(for: joinedAt)
        events = (inbox?.surveys ?? []).compactMap { survey in
            guard let when = survey.when, awaited.contains(when),
                  let event = latest(survey.id, when, recent, calendar), event.opensAt >= start, event.closesAt > now,
                  !hasAnswered(survey.id, round: event.round) else { return nil }
            return event
        }
    }

    private func latest(
        _ survey: String, _ when: MemberSurvey.When, _ recent: RecentHealth, _ calendar: Calendar
    ) -> SurveyEvent? {
        let user = connection.server.user
        func event(_ id: UUID, _ opens: Date, _ about: SurveyOccasion) -> SurveyEvent? {
            // Until the end of the next day.
            guard let closes = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: opens)) else { return nil }
            return SurveyEvent(survey: survey, round: "event-\(id.uuidString)", opensAt: opens, closesAt: closes, about: about)
        }
        /// One that every launch makes the same.
        func stable(_ kind: MemberSurvey.When.Kind, _ day: Date) -> UUID {
            UUID(for: user, Data("\(kind.rawValue) \(when.type ?? "") \(Int(day.timeIntervalSince1970))".utf8))
        }
        func isWanted(_ workout: RecentHealth.Reading) -> Bool {
            when.activities.map { $0.isEmpty || $0.contains(workout.name ?? "") } ?? true
                && workout.end.timeIntervalSince(workout.start) >= (when.minutes ?? 0) * 60
        }
        func isSkipped(_ date: Date) -> Bool { skipped.contains { $0.start <= date && date < $0.end } }

        switch MemberSurvey.When.Kind(rawValue: when.kind) {
        case .workout:
            guard let workout = recent.workouts.first(where: { isWanted($0) && !isSkipped($0.start) }) else { return nil }
            let sent = UUID(for: user, workout.id)
            return event(sent, workout.end, SurveyOccasion(
                .workout, start: workout.start, end: workout.end, id: sent, name: workout.name))
        case .noWorkout:
            // Without any workout in 90 days, Health access may just be off.
            guard let days = when.days, days > 0, let last = recent.workouts.first(where: isWanted),
                  let day = calendar.date(byAdding: .day, value: days, to: calendar.startOfDay(for: last.end)),
                  let opens = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: day) else { return nil }
            return event(stable(.noWorkout, last.end), opens, SurveyOccasion(.noWorkout, start: last.end))
        case .shortSleep:
            // Under two hours is a nap, or a watch that was charging.
            guard let hours = when.hours, let night = recent.night, !isSkipped(night.start),
                  night.asleep >= 2 * 3_600, night.asleep < hours * 3_600 else { return nil }
            // An hour later, in case they fall asleep again.
            return event(stable(.shortSleep, night.day), night.end.addingTimeInterval(3_600), SurveyOccasion(
                .shortSleep, start: night.start, end: night.end))
        case .reading:
            guard let type = when.type, let reading = recent.readings[type], !isSkipped(reading.start) else { return nil }
            // Once a day, however many there are.
            return event(stable(.reading, calendar.startOfDay(for: reading.end)), reading.end, SurveyOccasion(
                .reading, start: reading.start, end: reading.end, id: UUID(for: user, reading.id)))
        case .anytime, nil: return nil
        }
    }
}

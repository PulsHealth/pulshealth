import Charts
import PulsHealthSync
import SwiftUI

// Shared by the pages that draw the readings themselves rather than counts of
// them: Sleep Stages, Workouts, State of Mind, ECG and Blood Pressure. Each
// time a page opens they are read from HealthKit, and never stored.

/// A year of one type's readings: a spinner, an error, or the page's own cards.
struct LiveReadings<Reading: Sendable, Content: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    let title: String
    /// Invented readings for a scripted debug run (`ExploreFixtures`).
    let fixture: @MainActor () -> [Reading]
    let load: @Sendable (HealthExplorer, Date) async throws -> [Reading]
    @ViewBuilder let content: ([Reading]) -> Content
    @State private var readings: [Reading] = []
    @State private var isLoading = true
    @State private var error: String?

    var body: some View {
        Group {
            if !readings.isEmpty {
                content(readings)
            } else {
                CardSection(title) {
                    if isLoading {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                    } else if let error {
                        Text(error).font(.subheadline).foregroundStyle(.orange)
                    } else {
                        Text("None in the past year").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .task(id: scenePhase) { if scenePhase == .active { await read() } }
    }

    private func read() async {
        defer { if !Task.isCancelled { isLoading = false } }
        #if DEBUG
        if ExploreFixtures.isEnabled {
            readings = fixture()
            return
        }
        #endif
        let calendar = Calendar.current
        let from = calendar.date(byAdding: .day, value: -ExploreModel.lookbackDays, to: Date()) ?? Date()
        do {
            let result = try await load(model.explore.explorer, calendar.startOfDay(for: from))
            guard !Task.isCancelled else { return }
            readings = result
            error = nil
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            self.error = ExploreModel.friendlyMessage(for: error)
        }
    }
}

extension TimeWindow {
    /// The days a chart of this window spans, through the end of today.
    var range: ClosedRange<Date> {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let days = self == .month ? 30 : ExploreModel.lookbackDays
        return (calendar.date(byAdding: .day, value: -days, to: end) ?? today)...end
    }

    /// What one bar covers: a day, or a week of the year.
    var grain: Calendar.Component { self == .month ? .day : .weekOfYear }

    func bucket(of date: Date) -> DateInterval {
        Calendar.current.dateInterval(of: grain, for: date) ?? DateInterval(start: date, duration: 86_400)
    }

    /// A bar's date for the card's title.
    func label(_ start: Date) -> String {
        let date = start.shown(date: .abbreviated, time: .omitted)
        return self == .year
            ? String(localized: "Week of \(date)", comment: "The week that starts on this date: Week of Sep 28, 2026") : date
    }
}

struct WindowPicker: View {
    @Binding var window: TimeWindow

    var body: some View {
        Picker("Window", selection: $window) {
            ForEach(TimeWindow.allCases) { Text(Self.title($0)).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    private static func title(_ window: TimeWindow) -> String {
        switch window {
        case .month: String(localized: "30 d", comment: "30 days, as short as possible: a button above a chart")
        case .year: String(localized: "1 y", comment: "1 year, as short as possible: a button above a chart")
        }
    }
}

/// Totals under a chart: side by side, or stacked at the largest text sizes,
/// where a number would otherwise break in two.
struct StatRow<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ViewBuilder let content: Content

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        layout { content }
    }
}

/// The newest readings, a few at first and more on request.
struct RecentReadings: View {
    struct Row: Identifiable {
        let id: AnyHashable
        let title: String
        let detail: String
        var value: String?
    }

    let title: String
    var subtitle: String?
    /// Newest first.
    let rows: [Row]
    @State private var limit = 5

    var body: some View {
        CardSection(title, subtitle: subtitle) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(rows.prefix(limit)) { row in
                    if row.id != rows.first?.id { Divider() }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            text(row)
                            Spacer(minLength: 8)
                            value(row)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            text(row)
                            value(row)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                if rows.count > limit {
                    Divider()
                    Button("Show More") { limit += 20 }
                        .font(.subheadline.weight(.medium))
                        .buttonStyle(.borderless)
                }
            }
        }
    }

    private func text(_ row: Row) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(row.title).font(.subheadline.weight(.medium))
            Text(row.detail).font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func value(_ row: Row) -> some View {
        if let value = row.value {
            Text(value).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
}

extension Date {
    /// "Dec 14, 2026 at 7:32 AM", as the lists of readings say it.
    var readingLabel: String { shown(date: .abbreviated, time: .shortened) }
}

/// The invented readings of a scripted debug run; none in a release build,
/// which has no `ExploreFixtures`.
@MainActor
enum DebugReadings {
    #if DEBUG
    static var nights: [SleepNight] { ExploreFixtures.nights }
    static var workoutReadings: [WorkoutReading] { ExploreFixtures.workoutReadings }
    static func workoutContents(_ workout: WorkoutReading) -> WorkoutContents? { ExploreFixtures.contents(of: workout) }
    static var moods: [MoodReading] { ExploreFixtures.moods }
    static var ecgs: [ECGReading] { ExploreFixtures.ecgs }
    static var bloodPressure: [BloodPressureReading] { ExploreFixtures.bloodPressure }
    #else
    static var nights: [SleepNight] { [] }
    static var workoutReadings: [WorkoutReading] { [] }
    static func workoutContents(_ workout: WorkoutReading) -> WorkoutContents? { nil }
    static var moods: [MoodReading] { [] }
    static var ecgs: [ECGReading] { [] }
    static var bloodPressure: [BloodPressureReading] { [] }
    #endif
}

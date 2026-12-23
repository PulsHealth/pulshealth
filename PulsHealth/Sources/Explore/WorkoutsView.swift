import Charts
import PulsHealthSync
import SwiftUI

/// The Workouts page's own cards: time per week, then the newest workouts.
struct WorkoutsSections: View {
    let workouts: [WorkoutReading]
    let color: Color
    @State private var selection: Date?

    private struct Week: Identifiable {
        let start: Date
        let duration: TimeInterval
        let count: Int
        var id: Date { start }
    }

    private var weeks: [Week] {
        Dictionary(grouping: workouts) { TimeWindow.year.bucket(of: $0.start).start }
            .map { Week(start: $0.key, duration: $0.value.map(\.duration).reduce(0, +), count: $0.value.count) }
            .sorted { $0.start < $1.start }
    }

    var body: some View {
        let weeks = weeks
        let thisWeek = TimeWindow.year.bucket(of: Date()).start
        let selected = selection.flatMap { date in
            weeks.first { $0.start == TimeWindow.year.bucket(of: date).start }
        }
        CardSection(selected.map(readout) ?? "Time per week") {
            chart(weeks, selected: selected)
            Divider()
            StatRow {
                StatTile(label: "This week", value: time(weeks.last.flatMap { $0.start == thisWeek ? $0.duration : nil } ?? 0))
                if let average = average(weeks, before: thisWeek) {
                    StatTile(label: "Weekly average", value: time(average))
                }
            }
        }
        RecentReadings(title: "Recent workouts", rows: workouts.reversed().map(row))
    }

    /// Over every finished week since the first workout, the empty ones too.
    private func average(_ weeks: [Week], before thisWeek: Date) -> TimeInterval? {
        guard let first = weeks.first?.start, first < thisWeek else { return nil }
        let count = Calendar.current.dateComponents([.weekOfYear], from: first, to: thisWeek).weekOfYear ?? 0
        guard count > 0 else { return nil }
        return weeks.filter { $0.start < thisWeek }.map(\.duration).reduce(0, +) / Double(count)
    }

    /// Hours and minutes: a big week is "26h", not "1d 2h".
    private func time(_ seconds: TimeInterval) -> String {
        guard seconds > 0 else { return "None" }
        return Duration.seconds(seconds.rounded()).formatted(
            .units(allowed: [.hours, .minutes], width: .narrow, maximumUnitCount: 2))
    }

    private func readout(_ week: Week) -> String {
        "\(TimeWindow.year.label(week.start)) · \(time(week.duration)) · \(week.count) \(week.count == 1 ? "workout" : "workouts")"
    }

    private func row(_ workout: WorkoutReading) -> RecentReadings.Row {
        var parts = [time(workout.duration)]
        if let meters = workout.distanceMeters, meters > 0,
           let unit = HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierDistanceWalkingRunning")?.displayUnit() {
            parts.append("\(formatValue(unit.value(meters))) \(unit.label ?? "")")
        }
        return RecentReadings.Row(
            id: workout.id, title: TypeKnowledge.humanize(workout.activity), detail: workout.start.readingLabel,
            value: parts.joined(separator: " · "))
    }

    private func chart(_ weeks: [Week], selected: Week?) -> some View {
        Chart(weeks) { week in
            BarMark(
                x: .value("Week", week.start, unit: .weekOfYear), y: .value("Hours", week.duration / 3_600))
            .foregroundStyle(selected == nil || selected?.id == week.id ? color : color.opacity(0.4))
        }
        .chartXSelection(value: $selection)
        .chartXScale(domain: TimeWindow.year.range)
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel { if let hours = value.as(Double.self) { Text("\(formatValue(hours)) h") } }
            }
        }
        .chartXAxis { AxisMarks { _ in AxisValueLabel() } }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(height: 200)
        .accessibilityLabel("Workout time per week over a year")
    }
}

#if DEBUG
extension ExploreFixtures {
    static var workoutReadings: [WorkoutReading] {
        let kinds: [(name: String, minutes: Double, metersPerMinute: Double?)] = [
            ("running", 41, 172), ("cycling", 73, 390), ("functional_strength_training", 35, nil),
            ("running", 28, 180), ("walking", 48, 84), ("yoga", 30, nil),
        ]
        return (0..<ExploreModel.lookbackDays).reversed().compactMap { offset in
            // Two weeks off in the summer.
            guard offset % 3 == 0, !(160..<174).contains(offset) else { return nil }
            let kind = kinds[(offset / 3) % kinds.count]
            let minutes = kind.minutes * (1 + 0.25 * sin(Double(offset)))
            return WorkoutReading(
                start: daysAgo(offset).addingTimeInterval(offset == 0 ? 60 : 7.4 * 3_600), activity: kind.name,
                duration: minutes * 60, energyKcal: minutes * 9, distanceMeters: kind.metersPerMinute.map { $0 * minutes })
        }
    }
}
#endif

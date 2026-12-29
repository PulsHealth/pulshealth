import Charts
import PulsHealthSync
import SwiftUI

/// The Workouts page's own cards: the newest workouts, then the time per week.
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
        Section {
            Text("Recent workouts").font(.headline).listRowSeparator(.hidden, edges: .bottom)
            ForEach(workouts.suffix(5).reversed()) { workout in
                NavigationLink { WorkoutPageView(workout: workout) } label: { WorkoutRow(workout: workout) }
            }
            NavigationLink { AllWorkoutsView() } label: {
                Text("Show All Workouts").foregroundStyle(Color.accentColor)
            }
        }
        CardSection(selected.map(readout) ?? String(localized: "Time per week", comment: "Card title: workout time")) {
            chart(weeks, selected: selected)
            Divider()
            StatRow {
                StatTile(
                    label: String(localized: "This week"),
                    value: WorkoutText.time(weeks.last.flatMap { $0.start == thisWeek ? $0.duration : nil } ?? 0))
                if let average = average(weeks, before: thisWeek) {
                    StatTile(label: String(localized: "Weekly average"), value: WorkoutText.time(average))
                }
            }
        }
    }

    /// Over every finished week since the first workout, the empty ones too.
    private func average(_ weeks: [Week], before thisWeek: Date) -> TimeInterval? {
        guard let first = weeks.first?.start, first < thisWeek else { return nil }
        let count = Calendar.current.dateComponents([.weekOfYear], from: first, to: thisWeek).weekOfYear ?? 0
        guard count > 0 else { return nil }
        return weeks.filter { $0.start < thisWeek }.map(\.duration).reduce(0, +) / Double(count)
    }

    private func readout(_ week: Week) -> String {
        let count = String(localized: "\(week.count) workouts")
        return "\(TimeWindow.year.label(week.start)) · \(WorkoutText.time(week.duration)) · \(count)"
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
                AxisValueLabel { if let hours = value.as(Double.self) { Text("\(formatValue(hours)) h", comment: "Hours, short, on a chart's axis") } }
            }
        }
        .chartXAxis { AxisMarks(values: ChartDates.marks) { _ in AxisValueLabel() } }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(height: 200)
        .accessibilityLabel("Workout time per week over a year")
    }
}

/// A workout in a list: what, when, how long and how far.
struct WorkoutRow: View {
    let workout: WorkoutReading

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                text
                Spacer(minLength: 8)
                value
            }
            VStack(alignment: .leading, spacing: 2) {
                text
                value
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(TypeKnowledge.valueName(workout.activity)).font(.subheadline.weight(.medium))
            Text(workout.start.readingLabel).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var value: some View {
        Text([WorkoutText.time(workout.duration), WorkoutText.distance(workout.distanceMeters)]
            .compactMap { $0 }.joined(separator: " · "))
            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
    }
}

enum WorkoutText {
    /// Hours and minutes: a big week is "26h", not "1d 2h".
    static func time(_ seconds: TimeInterval) -> String {
        guard seconds > 0 else { return String(localized: "None", comment: "No workout time in this week") }
        return Duration.seconds(seconds.rounded()).shown(
            .units(allowed: [.hours, .minutes], width: .narrow, maximumUnitCount: 2))
    }

    /// Nil when it went nowhere.
    static func distance(_ meters: Double?) -> String? {
        guard let meters, meters > 0,
              let unit = HealthTypeCatalog.descriptor(for: "HKQuantityTypeIdentifierDistanceWalkingRunning")?.displayUnit()
        else { return nil }
        return "\(formatValue(unit.value(meters))) \(unit.label ?? "")"
    }
}

#if DEBUG
extension ExploreFixtures {
    static var workoutReadings: [WorkoutReading] {
        SampleYear.workouts.filter { $0.daysAgo < ExploreModel.lookbackDays }.map { workout in
            // Today's is over by now, whatever the hour.
            let planned = daysAgo(workout.daysAgo).addingTimeInterval(workout.startMinute * 60)
            let latest = max(now.addingTimeInterval(-(workout.minutes + 30) * 60), daysAgo(0).addingTimeInterval(60))
            return WorkoutReading(
                start: min(planned, latest),
                activity: workout.activity, duration: workout.minutes * 60, energyKcal: workout.kcal,
                distanceMeters: workout.meters)
        }
    }

    /// The newest run and hour of weights with everything a watch records; the
    /// others with their totals and a heart rate.
    static func contents(of workout: WorkoutReading) -> WorkoutContents? {
        guard isEnabled else { return nil }
        let prefix = "HKQuantityTypeIdentifier"
        let isRun = workout.activity == "running" && (8_400...8_600).contains(workout.distanceMeters ?? 0)
        let isWeights = workout.activity == "functional_strength_training"
        func series(_ type: String, _ text: String, unit: Double = 1) -> WorkoutSeriesPayload {
            WorkoutSeriesPayload(workoutUUID: workout.id, type: prefix + type, points: SampleYear.curve(text, columns: 2).map {
                SeriesPoint(t: workout.start.addingTimeInterval($0[0]), value: $0[1] / unit)
            })
        }
        var curves: [WorkoutSeriesPayload] = [], route: [RoutePoint] = []
        if isRun {
            curves = [
                series("HeartRate", SampleYearData.runHeartRate), series("RunningPower", SampleYearData.runPower),
                series("DistanceWalkingRunning", SampleYearData.runDistance, unit: 10),
                series("RunningSpeed", SampleYearData.runSpeed, unit: 100),
            ]
            route = SampleYear.curve(SampleYearData.runRoute, columns: 4).map {
                RoutePoint(t: workout.start.addingTimeInterval($0[0]), lat: $0[1] / 1e5, lon: $0[2] / 1e5, alt: $0[3] / 10)
            }
        } else if isWeights {
            curves = [series("HeartRate", SampleYearData.weightsHeartRate)]
        } else {
            curves = [WorkoutSeriesPayload(
                workoutUUID: workout.id, type: prefix + "HeartRate",
                points: (0..<Int(workout.duration / 20)).map { index in
                    SeriesPoint(
                        t: workout.start.addingTimeInterval(Double(index) * 20),
                        value: (min(Double(index) * 2.5, 48) + 92 + 4 * SampleYear.wander(index, "workout")).rounded())
                })]
        }
        var stats: [String: WorkoutStat] = [prefix + "BasalEnergyBurned": WorkoutStat(sum: workout.duration / 60 * 1.3)]
        for curve in curves {
            // The curves of a workout started later than its sample's are longer.
            let values = curve.points.filter { $0.t < workout.start.addingTimeInterval(workout.duration) }.map(\.value)
            guard !values.isEmpty else { continue }
            let sum = values.reduce(0, +)
            stats[curve.type] = curve.type.contains("Distance")
                ? WorkoutStat(sum: sum) : WorkoutStat(min: values.min(), avg: sum / Double(values.count), max: values.max())
        }
        if isRun { stats[prefix + "StepCount"] = WorkoutStat(sum: workout.duration / 60 * 164) }
        // The run's curves go on to its end, past the minutes the list rounds to.
        let seconds = max(workout.duration, curves.flatMap(\.points).map { $0.t.timeIntervalSince(workout.start) }.max() ?? 0)
        let end = workout.start.addingTimeInterval(seconds)
        var contents = WorkoutContents(
            sample: SyncSample(
                uuid: workout.id, type: HealthTypeCatalog.workoutIdentifier, kind: .workout,
                start: workout.start, end: end, sourceName: "Apple Watch",
                metadata: isRun ? ["HKElevationAscended": .number(73)] : nil,
                workout: WorkoutDetail(
                    activityType: workout.activity, duration: seconds,
                    totalEnergyKcal: workout.energyKcal, totalDistanceMeters: workout.distanceMeters,
                    statistics: stats.compactMapValues { $0.sum ?? $0.avg }, statisticsDetail: stats)),
            route: route, series: curves)
        let last = contents.points(prefix + "HeartRate").suffix(5).map(\.value).max() ?? 120
        contents.recovery = (0..<34).map { index in
            let seconds = Double(index) * 5 + 2
            return SeriesPoint(
                t: end.addingTimeInterval(seconds),
                value: (92 + (last - 92) * exp(-seconds / 70) + 1.5 * SampleYear.wander(index, "recovery")).rounded())
        }
        contents.zones = contents.zones(limits: [124, 139, 154, 169])
        return contents
    }
}
#endif

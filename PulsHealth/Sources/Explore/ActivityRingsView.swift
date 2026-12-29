import Charts
import HealthKit
import HealthKitUI
import PulsHealthSync
import SwiftUI

// The Activity Rings page's own cards: the rings of one day with the week
// around it, then Move, Exercise or Stand over time against its goal. Rings
// are a value and a goal per day, so the other pages' reading counts, range
// and sources would say nothing here. The days are read from HealthKit each
// time the page opens and never stored.

/// One ring, and how to read it from a day's row.
enum RingMetric: String, CaseIterable, Identifiable {
    case move = "Move"
    case exercise = "Exercise"
    case stand = "Stand"

    var id: String { rawValue }

    /// The name on screen, as the Activity app calls the ring.
    var title: String {
        switch self {
        case .move: String(localized: "Move", comment: "An activity ring, as Apple calls it in the Activity app")
        case .exercise: String(localized: "Exercise", comment: "An activity ring, as Apple calls it in the Activity app")
        case .stand: String(localized: "Stand", comment: "An activity ring, as Apple calls it in the Activity app")
        }
    }

    var color: Color {
        switch self {
        case .move: .pink
        case .exercise: .green
        case .stand: .cyan
        }
    }

    func value(_ row: ActivitySummaryRow) -> Double? {
        switch self {
        case .move: row.moveMode == 1 ? row.moveTimeMin : row.moveKcal
        case .exercise: row.exerciseMin
        case .stand: row.standHours
        }
    }

    /// Nil when the day had none: HealthKit reports a goal never set as zero.
    func goal(_ row: ActivitySummaryRow) -> Double? {
        let goal = switch self {
        case .move: row.moveMode == 1 ? row.moveTimeGoalMin : row.moveGoalKcal
        case .exercise: row.exerciseGoalMin
        case .stand: row.standGoalHours
        }
        return goal.flatMap { $0 > 0 ? $0 : nil }
    }

    /// Move counts minutes instead of calories for people who chose that.
    func unit(_ row: ActivitySummaryRow?) -> String {
        switch self {
        case .move: row?.moveMode == 1
            ? String(localized: "min", comment: "Unit: minutes, short")
            : String(localized: "kcal", comment: "Unit: kilocalories")
        case .exercise: String(localized: "min", comment: "Unit: minutes, short")
        case .stand: String(localized: "hr", comment: "Unit: hours, short")
        }
    }

    func isMet(_ row: ActivitySummaryRow) -> Bool {
        guard let value = value(row), let goal = goal(row) else { return false }
        return value >= goal
    }

    /// The rings these days have. Without an Apple Watch only Move is
    /// recorded, and two rings stuck at zero would read as failures.
    static func recorded(in rows: [ActivitySummaryRow]) -> [RingMetric] {
        allCases.filter { metric in
            metric == .move || rows.contains { (metric.value($0) ?? 0) > 0 }
        }
    }
}

/// How often a ring was closed over some days. Today counts only once it is:
/// a day that is not over has not missed its goal.
struct RingStats: Equatable {
    var met = 0
    var days = 0
    var average: Double?

    init(_ rows: [ActivitySummaryRow], metric: RingMetric, now: Date = Date(), calendar: Calendar = .current) {
        let finished = rows.filter { !calendar.isDate($0.date, inSameDayAs: now) }
        let counted = rows.filter {
            metric.goal($0) != nil && (metric.isMet($0) || !calendar.isDate($0.date, inSameDayAs: now))
        }
        met = counted.filter(metric.isMet).count
        days = counted.count
        let values = finished.compactMap(metric.value)
        average = values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}

struct ActivityRingsSections: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var rows: [ActivitySummaryRow] = []
    @State private var isLoading = true
    @State private var error: String?

    var body: some View {
        Group {
            if rows.isEmpty {
                CardSection(
                    isLoading ? String(localized: "Rings", comment: "Card title: the activity rings")
                        : error == nil ? String(localized: "No data") : String(localized: "Could not read your rings")
                ) {
                    if isLoading {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                    } else if let error {
                        Text(error).font(.subheadline).foregroundStyle(.orange)
                    }
                }
            } else {
                RingDaySection(rows: rows, metrics: RingMetric.recorded(in: rows))
                RingHistorySection(
                    rows: rows, metrics: RingMetric.recorded(in: rows),
                    readableSince: model.explore.quickFacts[HealthTypeCatalog.activitySummaryIdentifier]?.readableSince)
            }
        }
        // Again on every return to the app: today's rings move all day.
        .task(id: scenePhase) { if scenePhase == .active { await load() } }
    }

    private func load() async {
        #if DEBUG
        if ExploreFixtures.isEnabled {
            rows = ExploreFixtures.rings
            isLoading = false
            return
        }
        #endif
        let calendar = Calendar.current
        let from = calendar.date(byAdding: .day, value: -ExploreModel.lookbackDays, to: Date()) ?? Date()
        do {
            rows = try await model.explore.explorer.activityRings(from: calendar.startOfDay(for: from))
            error = nil
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            self.error = ExploreModel.friendlyMessage(for: error)
        }
        isLoading = false
    }
}

// MARK: - One day

private struct RingDaySection: View {
    let rows: [ActivitySummaryRow]
    let metrics: [RingMetric]
    @State private var selection: Date?

    private var calendar: Calendar { .current }

    /// The seven days up to the newest one recorded.
    private var week: [(day: Date, row: ActivitySummaryRow?)] {
        guard let last = rows.last?.date else { return [] }
        return (0..<7).reversed().map { offset in
            let day = calendar.date(byAdding: .day, value: -offset, to: last) ?? last
            return (day, rows.last { calendar.isDate($0.date, inSameDayAs: day) })
        }
    }

    private var shown: ActivitySummaryRow? {
        guard let selection else { return rows.last }
        return rows.last { calendar.isDate($0.date, inSameDayAs: selection) } ?? rows.last
    }

    var body: some View {
        if let shown {
            CardSection(title(shown.date)) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 20) { day(shown) }
                    VStack(alignment: .leading, spacing: 16) { day(shown) }
                }
                .padding(.vertical, 4)
                Divider()
                HStack(spacing: 0) {
                    ForEach(week, id: \.day) { entry in
                        weekday(entry.day, row: entry.row, isShown: calendar.isDate(entry.day, inSameDayAs: shown.date))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func day(_ row: ActivitySummaryRow) -> some View {
        Rings(row: row).frame(width: 132, height: 132)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(metrics) { metric in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Circle().fill(metric.color).frame(width: 8, height: 8).accessibilityHidden(true)
                        Text(metric.title).font(.caption).foregroundStyle(.secondary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(metric.value(row).map(ringNumber) ?? String(localized: "None", comment: "No value for this activity ring on this day"))
                            .font(.title3.weight(.semibold).monospacedDigit())
                        Text(goalText(metric, row)).font(.footnote).foregroundStyle(.secondary)
                    }
                    .fixedSize()
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func goalText(_ metric: RingMetric, _ row: ActivitySummaryRow) -> String {
        let unit = metric.unit(row)
        guard let goal = metric.goal(row) else { return unit }
        return String(
            localized: "of \(ringNumber(goal)) \(unit)",
            comment: "Follows the day's value in large type: 340 of 500 kcal. The goal, then its unit")
    }

    private func weekday(_ day: Date, row: ActivitySummaryRow?, isShown: Bool) -> some View {
        Button { selection = day } label: {
            VStack(spacing: 6) {
                Text(day.shown(.dateTime.weekday(.narrow)))
                    .font(.caption.weight(isShown ? .bold : .regular))
                    // Colours, not `.primary`: in a button that is the tint.
                    .foregroundStyle(isShown ? Color.primary : Color(uiColor: .secondaryLabel))
                if let row {
                    Rings(row: row).frame(width: 36, height: 36)
                } else {
                    Circle().stroke(.quaternary, lineWidth: 4).padding(2).frame(width: 36, height: 36)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        // Each day its own target: a plain button in a list row shares the
        // whole row.
        .buttonStyle(.borderless)
        .disabled(row == nil)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityLabel(day.shown(date: .complete, time: .omitted))
        .accessibilityValue(row == nil ? String(localized: "No data") : "")
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    private func title(_ day: Date) -> String {
        if calendar.isDateInToday(day) { return String(localized: "Today") }
        if calendar.isDateInYesterday(day) { return String(localized: "Yesterday") }
        if calendar.isDate(day, equalTo: Date(), toGranularity: .year) {
            return day.shown(.dateTime.weekday(.wide).month(.abbreviated).day())
        }
        return day.shown(date: .abbreviated, time: .omitted)
    }
}

/// Apple's own rings (`HKActivityRingView`), on the black they are drawn for.
private struct Rings: View {
    let row: ActivitySummaryRow

    var body: some View {
        GeometryReader { geometry in
            RingView(row: row)
                .padding(geometry.size.width * 0.06)
                .background(.black, in: Circle())
        }
        .accessibilityHidden(true)
    }

    private struct RingView: UIViewRepresentable {
        let row: ActivitySummaryRow

        func makeUIView(context: Context) -> HKActivityRingView {
            let view = HKActivityRingView()
            view.isUserInteractionEnabled = false
            return view
        }

        func updateUIView(_ view: HKActivityRingView, context: Context) {
            view.setActivitySummary(summary, animated: false)
        }

        func sizeThatFits(_ proposal: ProposedViewSize, uiView: HKActivityRingView, context: Context) -> CGSize? {
            proposal.replacingUnspecifiedDimensions()
        }

        private var summary: HKActivitySummary {
            let summary = HKActivitySummary()
            func quantity(_ value: Double?, _ unit: HKUnit) -> HKQuantity {
                HKQuantity(unit: unit, doubleValue: value ?? 0)
            }
            if row.moveMode == 1 {
                summary.activityMoveMode = .appleMoveTime
                summary.appleMoveTime = quantity(row.moveTimeMin, .minute())
                summary.appleMoveTimeGoal = quantity(row.moveTimeGoalMin, .minute())
            } else {
                summary.activityMoveMode = .activeEnergy
                summary.activeEnergyBurned = quantity(row.moveKcal, .kilocalorie())
                summary.activeEnergyBurnedGoal = quantity(row.moveGoalKcal, .kilocalorie())
            }
            summary.appleExerciseTime = quantity(row.exerciseMin, .minute())
            summary.exerciseTimeGoal = row.exerciseGoalMin.map { quantity($0, .minute()) }
            summary.appleStandHours = quantity(row.standHours, .count())
            summary.standHoursGoal = row.standGoalHours.map { quantity($0, .count()) }
            return summary
        }
    }
}

private func ringNumber(_ value: Double) -> String {
    value.shown(.number.precision(.fractionLength(0)))
}

// MARK: - Over time

private struct RingHistorySection: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let rows: [ActivitySummaryRow]
    let metrics: [RingMetric]
    let readableSince: Date?
    @State private var metric: RingMetric = .move
    @State private var window: TimeWindow = .month
    @State private var selection: Date?

    private struct Bar: Identifiable {
        let start: Date
        let end: Date
        let value: Double
        let goal: Double?
        var id: Date { start }
        var isMet: Bool { goal.map { value >= $0 } ?? true }
    }

    private var calendar: Calendar { .current }

    private var range: ClosedRange<Date> {
        let today = calendar.startOfDay(for: Date())
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let days = window == .month ? 30 : ExploreModel.lookbackDays
        return (calendar.date(byAdding: .day, value: -days, to: end) ?? today)...end
    }

    /// The window's days, in the newest day's Move unit: calories and minutes
    /// do not share an axis.
    private var shown: [ActivitySummaryRow] {
        let start = range.lowerBound
        return rows.filter { $0.date >= start && (metric != .move || $0.moveMode == rows.last?.moveMode) }
    }

    /// A bar a day, or over the year each week's daily average, without the
    /// day that is not over.
    private func bars(_ rows: [ActivitySummaryRow]) -> [Bar] {
        if window == .month {
            return rows.compactMap { row in
                metric.value(row).map {
                    Bar(start: row.date, end: calendar.date(byAdding: .day, value: 1, to: row.date) ?? row.date,
                        value: $0, goal: metric.goal(row))
                }
            }
        }
        let weeks = Dictionary(grouping: rows.filter { !calendar.isDateInToday($0.date) }) {
            calendar.dateInterval(of: .weekOfYear, for: $0.date)?.start ?? $0.date
        }
        return weeks.keys.sorted().compactMap { start in
            let values = (weeks[start] ?? []).compactMap(metric.value)
            let goals = (weeks[start] ?? []).compactMap(metric.goal)
            guard !values.isEmpty else { return nil }
            return Bar(
                start: start, end: calendar.date(byAdding: .day, value: 7, to: start) ?? start,
                value: values.reduce(0, +) / Double(values.count),
                goal: goals.isEmpty ? nil : goals.reduce(0, +) / Double(goals.count))
        }
    }

    private func readout(_ bar: Bar) -> String {
        let value = ringNumber(bar.value)
        let unit = metric.unit(rows.last)
        let reached = bar.goal.map {
            String(
                localized: "\(value) of \(ringNumber($0)) \(unit)",
                comment: "An activity ring's value, its goal and their unit: 340 of 500 kcal")
        } ?? "\(value) \(unit)"
        return "\(window.label(bar.start)) · \(reached)"
    }

    var body: some View {
        let shown = shown
        let bars = bars(shown)
        let selected = selection.flatMap { date in bars.first { date >= $0.start && date < $0.end } }
        let stats = RingStats(shown, metric: metric)
        CardSection(selected.map(readout) ?? (window == .month
            ? String(localized: "Each day", comment: "Card title: a chart with a bar per day")
            : String(localized: "Daily average, by week", comment: "Card title: a chart with a bar per week"))) {
            if metrics.count > 1 {
                Picker("Ring", selection: $metric) {
                    ForEach(metrics) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            WindowPicker(window: $window)
            if bars.isEmpty {
                Text("No values")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                chart(bars, selected: selected)
                Divider()
                // Side by side, the largest text would break inside a number.
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                layout {
                    if stats.days > 0 {
                        StatTile(
                            label: String(localized: "Goal met", comment: "On how many days the goal was met"),
                            value: stats.met.shown(),
                            unit: String(
                                localized: "of \(stats.days) days",
                                comment: "Follows a number in large type: 21 of 30 days"))
                    }
                    if let average = stats.average {
                        StatTile(
                            label: String(localized: "Daily average"), value: ringNumber(average),
                            unit: metric.unit(rows.last))
                    }
                }
            }
            if let readableSince, readableSince > range.lowerBound {
                Text("Health access starts \(readableSince.shown(date: .abbreviated, time: .omitted))")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func chart(_ bars: [Bar], selected: Bar?) -> some View {
        Chart {
            ForEach(bars) { bar in
                let inset = bar.end.timeIntervalSince(bar.start) * 0.1
                RectangleMark(
                    xStart: .value("From", bar.start.addingTimeInterval(inset)),
                    xEnd: .value("To", bar.end.addingTimeInterval(-inset)),
                    yStart: .value(metric.title, 0), yEnd: .value(metric.title, bar.value))
                // Full colour for a goal met, so the good days stand out.
                .foregroundStyle(metric.color.opacity(selected.map { $0.id == bar.id } ?? bar.isMet ? 1 : 0.4))
            }
            ForEach(bars) { bar in
                if let goal = bar.goal {
                    // A dash per bar, not one line: goals change, and there
                    // may be days missing between two of them.
                    RuleMark(
                        xStart: .value("From", bar.start), xEnd: .value("To", bar.end),
                        y: .value("Goal", goal))
                    // The colour, not `.primary`: in a chart that is the tint.
                    .foregroundStyle(Color.primary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
            }
        }
        .chartXSelection(value: $selection)
        .chartXScale(domain: range)
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 4)) }
        .chartXAxis { AxisMarks(values: ChartDates.marks) { _ in AxisValueLabel() } }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(height: 200)
        .accessibilityLabel(window == .month
            ? String(localized: "\(metric.title) and its goal over 30 days", comment: "A chart. The name of an activity ring").withLocalDigits
            : String(localized: "\(metric.title) and its goal over a year", comment: "A chart. The name of an activity ring"))
    }
}

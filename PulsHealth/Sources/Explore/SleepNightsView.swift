import Charts
import PulsHealthSync
import SwiftUI

/// The Sleep Stages page's own chart: each night stacked by stage, or over the
/// year each week's average night.
struct SleepNightsSection: View {
    let nights: [SleepNight]
    @State private var window: TimeWindow = .month
    @State private var selection: Date?

    private struct Bar: Identifiable {
        let start: Date
        /// Seconds per stage; a night with no sleep recorded has only `inBed`.
        let stages: [SleepNight.Stage: TimeInterval]
        let asleep: TimeInterval
        let inBed: TimeInterval
        var id: Date { start }
    }

    /// The longest sleep that ended on each day; the rest are naps. A night
    /// known only as time in bed is still longer than a nap with stages.
    private var shown: [SleepNight] {
        let first = window.range.lowerBound
        return Dictionary(grouping: nights.filter { $0.day >= first }, by: \.day)
            .compactMap { $0.value.max { max($0.asleep, $0.inBed) < max($1.asleep, $1.inBed) } }
            .sorted { $0.day < $1.day }
    }

    private func bars(_ nights: [SleepNight]) -> [Bar] {
        Dictionary(grouping: nights) { window.bucket(of: $0.day).start }.sorted { $0.key < $1.key }.map { start, own in
            // A night without sleep recorded would pull the average down.
            let slept = own.filter { $0.asleep > 0 }
            let count = Double(max(slept.count, 1))
            var stages: [SleepNight.Stage: TimeInterval] = [:]
            for night in slept { stages.merge(night.stages) { $0 + $1 } }
            return Bar(
                start: start, stages: stages.mapValues { $0 / count },
                asleep: slept.map(\.asleep).reduce(0, +) / count,
                inBed: own.map(\.inBed).reduce(0, +) / Double(own.count))
        }
    }

    private static func name(_ stage: SleepNight.Stage) -> String {
        switch stage {
        case .deep: String(localized: "Deep", comment: "A sleep stage, as Apple Health calls it")
        case .core: String(localized: "Core", comment: "A sleep stage, as Apple Health calls it")
        case .rem: String(localized: "REM", comment: "A sleep stage, as Apple Health calls it")
        case .unspecified: String(localized: "Asleep", comment: "Sleep without a known stage. Must differ from the names of the stages")
        case .awake: String(localized: "Awake", comment: "Awake during the night, shown beside the sleep stages")
        }
    }

    private static func color(_ stage: SleepNight.Stage) -> Color {
        switch stage {
        case .deep: .indigo
        case .core: .blue
        case .rem: .cyan
        case .unspecified: .teal
        case .awake: .orange
        }
    }

    private static var inBedName: String { String(localized: "In bed", comment: "Time in bed, shown beside the sleep stages") }

    var body: some View {
        let shown = shown
        let bars = bars(shown)
        let selected = selection.flatMap { date in bars.first { $0.start == window.bucket(of: date).start } }
        let slept = shown.filter { $0.asleep > 0 }
        CardSection(selected.map(readout) ?? (window == .month
            ? String(localized: "Each night", comment: "Card title: a chart with a bar per night")
            : String(localized: "Average night, by week", comment: "Card title: a chart with a bar per week"))) {
            WindowPicker(window: $window)
            if bars.isEmpty {
                Text("None", comment: "No nights in the shown period").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 220)
            } else {
                chart(bars, selected: selected)
                if !slept.isEmpty {
                    Divider()
                    StatRow {
                        StatTile(label: String(localized: "Average asleep", comment: "Average time asleep per night"), value: average(slept.map(\.asleep)))
                        StatTile(label: String(localized: "Average awake", comment: "Average time awake per night"), value: average(slept.map { $0.stages[.awake] ?? 0 }))
                    }
                }
                if nights.filter({ $0.day >= window.range.lowerBound }).count > shown.count {
                    Text("The longest sleep of each day. Naps are left out.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func average(_ values: [TimeInterval]) -> String {
        durationString(values.reduce(0, +) / Double(max(values.count, 1)))
    }

    private func readout(_ bar: Bar) -> String {
        let time = bar.asleep > 0
            ? String(localized: "\(durationString(bar.asleep)) asleep", comment: "How long a night's sleep was: 7h 20m asleep")
            : String(localized: "\(durationString(bar.inBed)) in bed", comment: "How long someone was in bed: 7h 20m in bed")
        return "\(window.label(bar.start)) · \(time)"
    }

    private func chart(_ bars: [Bar], selected: Bar?) -> some View {
        let stages = SleepNight.Stage.allCases.filter { stage in bars.contains { ($0.stages[stage] ?? 0) > 0 } }
        let onlyInBed = bars.contains { $0.asleep == 0 && $0.inBed > 0 }
        return Chart(bars) { bar in
            ForEach(stages, id: \.self) { stage in
                BarMark(
                    x: .value("Night", bar.start, unit: window.grain),
                    y: .value("Hours", (bar.stages[stage] ?? 0) / 3_600))
                .foregroundStyle(by: .value("Stage", Self.name(stage)))
                .opacity(selected == nil || selected?.id == bar.id ? 1 : 0.4)
            }
            if bar.asleep == 0 {
                BarMark(
                    x: .value("Night", bar.start, unit: window.grain), y: .value("Hours", bar.inBed / 3_600))
                .foregroundStyle(by: .value("Stage", Self.inBedName))
                .opacity(selected == nil || selected?.id == bar.id ? 1 : 0.4)
            }
        }
        .chartForegroundStyleScale(
            domain: stages.map(Self.name) + (onlyInBed ? [Self.inBedName] : []),
            range: stages.map(Self.color) + (onlyInBed ? [Color.gray] : []))
        .chartXSelection(value: $selection)
        .chartXScale(domain: window.range)
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { value in
                AxisGridLine()
                AxisValueLabel { if let hours = value.as(Double.self) { Text("\(formatValue(hours)) h", comment: "Hours, short, on a chart's axis") } }
            }
        }
        .chartXAxis { AxisMarks(values: ChartDates.marks) { _ in AxisValueLabel() } }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(height: 240)
        .accessibilityLabel(window == .month ? String(localized: "Sleep stages over 30 days") : String(localized: "Sleep stages over a year"))
    }
}

#if DEBUG
extension ExploreFixtures {
    /// A year of nights with stages, some missing, a nap now and then and,
    /// in the oldest weeks, nights from an iPhone that knew only time in bed.
    static var nights: [SleepNight] {
        (0..<ExploreModel.lookbackDays).reversed().flatMap { offset -> [SleepNight] in
            let sample = SampleYear.day(offset)
            guard let bedtime = sample.bedtime else { return [] }
            let day = daysAgo(offset)
            let stages: [SleepNight.Stage: TimeInterval] = [
                .deep: sample.deepMinutes * 60, .rem: sample.remMinutes * 60, .core: sample.coreMinutes * 60,
                .awake: sample.awakeMinutes * 60,
            ]
            let length = stages.values.reduce(0, +)
            let start = day.addingTimeInterval(bedtime * 60)
            let night = SleepNight(
                day: day, start: start, end: start.addingTimeInterval(length), inBed: length,
                stages: offset > 330 ? [:] : stages)
            guard SampleYear.wander(offset, "naps") > 1.4 else { return [night] }
            let nap = day.addingTimeInterval(14 * 3_600)
            return [night, SleepNight(
                day: day, start: nap, end: nap.addingTimeInterval(2_400), inBed: 0, stages: [.core: 2_400])]
        }
    }
}
#endif

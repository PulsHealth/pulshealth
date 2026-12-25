import Charts
import PulsHealthSync
import SwiftUI

/// The State of Mind page's own cards: how pleasant the entries were, then
/// the feelings chosen most.
struct MoodSections: View {
    let moods: [MoodReading]
    let color: Color
    @State private var window: TimeWindow = .month
    @State private var selection: Date?

    private struct Point: Identifiable {
        let id: Int
        let date: Date
        let valence: Double
        let kind: String
    }

    private static let emotion = "Emotion"
    private static let dailyMood = "Daily mood"
    private static let average = "Weekly average"

    /// Every entry, or over the year each week's average.
    private var points: [Point] {
        let shown = moods.filter { $0.date >= window.range.lowerBound }
        if window == .month {
            return shown.enumerated().map { index, mood in
                Point(
                    id: index, date: mood.date, valence: mood.valence,
                    kind: mood.isDaily ? Self.dailyMood : Self.emotion)
            }
        }
        return Dictionary(grouping: shown) { window.bucket(of: $0.date).start }.sorted { $0.key < $1.key }
            .enumerated().map { index, week in
                Point(
                    id: index, date: week.key,
                    valence: week.value.map(\.valence).reduce(0, +) / Double(week.value.count), kind: Self.average)
            }
    }

    var body: some View {
        let points = points
        let selected = selection.flatMap { date in
            points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }
        CardSection(selected.map(readout) ?? (window == .month ? "How pleasant each entry was" : "How pleasant, by week")) {
            WindowPicker(window: $window)
            if points.isEmpty {
                Text("None").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 200)
            } else {
                chart(points, selected: selected)
            }
        }
        let feelings = feelings
        if !feelings.isEmpty {
            CardSection("Most common feelings", subtitle: "Past year") {
                ShareBars(rows: feelings, color: color)
            }
        }
    }

    private var feelings: [ShareBars.Row] {
        Dictionary(moods.flatMap(\.feelings).map { ($0, 1) }, uniquingKeysWith: +)
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }.prefix(8)
            .map {
                ShareBars.Row(
                    label: TypeKnowledge.humanize($0.key), measure: Double($0.value), measureText: $0.value.formatted())
            }
    }

    /// Apple's own seven steps, for a number nobody knows by itself.
    private static func word(_ valence: Double) -> String {
        switch valence {
        case ..<(-0.714): "Very unpleasant"
        case ..<(-0.428): "Unpleasant"
        case ..<(-0.142): "Slightly unpleasant"
        case ..<0.143: "Neutral"
        case ..<0.429: "Slightly pleasant"
        case ..<0.715: "Pleasant"
        default: "Very pleasant"
        }
    }

    private func readout(_ point: Point) -> String {
        "\(window == .year ? window.label(point.date) : point.date.readingLabel) · \(Self.word(point.valence))"
    }

    private func chart(_ points: [Point], selected: Point?) -> some View {
        let kinds = window == .month ? [Self.emotion, Self.dailyMood] : []
        return Chart(points) { point in
            if window == .year {
                LineMark(x: .value("Date", point.date, unit: .weekOfYear), y: .value("Pleasantness", point.valence))
                    .foregroundStyle(color)
                    .interpolationMethod(.monotone)
            } else {
                PointMark(x: .value("Date", point.date), y: .value("Pleasantness", point.valence))
                    // By kind too, though both have one colour: the legend
                    // of a symbol alone takes the app's tint.
                    .foregroundStyle(by: .value("Kind", point.kind))
                    .symbol(by: .value("Kind", point.kind))
                    .opacity(selected == nil || selected?.id == point.id ? 1 : 0.4)
            }
        }
        // Fixed, or the two would swap with whichever came first.
        .chartForegroundStyleScale(domain: kinds, range: kinds.map { _ in color })
        .chartSymbolScale(domain: kinds, range: [BasicChartSymbolShape.circle, .cross])
        .chartXSelection(value: $selection)
        .chartXScale(domain: window.range)
        .chartYScale(domain: -1...1)
        .chartYAxis {
            AxisMarks(values: [-1, 0, 1]) { value in
                AxisGridLine()
                AxisValueLabel {
                    Text(value.index == 0 ? "Unpleasant" : value.index == 1 ? "Neutral" : "Pleasant")
                }
            }
        }
        .chartXAxis { AxisMarks { _ in AxisValueLabel() } }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(height: 220)
        .accessibilityLabel("How pleasant entries were over \(window == .month ? "30 days" : "a year")")
    }
}

#if DEBUG
extension ExploreFixtures {
    static var moods: [MoodReading] {
        let good = ["calm", "content", "happy", "grateful", "excited"], bad = ["stressed", "drained", "worried", "annoyed"]
        return (0..<ExploreModel.lookbackDays).reversed().flatMap { offset -> [MoodReading] in
            guard offset == 0 || SampleYear.wander(offset, "mood not logged") < 1 else { return [] }
            let mood = 0.25 + 0.38 * SampleYear.wander(offset, "mood")
            func reading(_ hour: Double, _ valence: Double, daily: Bool) -> MoodReading {
                let words = valence < 0 ? bad : good
                return MoodReading(
                    date: daysAgo(offset).addingTimeInterval(offset == 0 ? 60 : hour * 3_600), isDaily: daily,
                    valence: min(max(valence, -1), 1),
                    feelings: [words[(offset * offset) % words.count]] + (offset % 4 == 0 ? [words[0]] : []))
            }
            return [reading(13, mood, daily: false)] + (offset % 2 == 0 ? [reading(21, mood * 0.7 + 0.1, daily: true)] : [])
        }
    }
}
#endif

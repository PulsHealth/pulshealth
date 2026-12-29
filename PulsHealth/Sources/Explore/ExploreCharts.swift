import Charts
import PulsHealthSync
import SwiftUI

// The Explore tab's charts. One series each, in the type's category colour.
// A touched value is read out in the card's title, never on the plot.
// Bounded plots cap axis text at xxxLarge. Card titles
// keep the requested Dynamic Type size, and Charts retains its data semantics.

/// A number in a type's unit, with as many decimals as its size warrants.
func formatValue(_ value: Double) -> String {
    let magnitude = abs(value)
    if magnitude >= 1_000 { return value.shown(.number.precision(.fractionLength(0))) }
    if magnitude >= 10 { return value.shown(.number.precision(.fractionLength(0...1))) }
    return value.shown(.number.precision(.fractionLength(0...2)))
}

/// The two ends of a mark, as VoiceOver reads a chart.
private enum ChartLabel {
    static var from: String { String(localized: LocalizedStringResource("chart.from", defaultValue: "From", comment: "For VoiceOver: where a range in a chart starts")) }
    static var to: String { String(localized: "To", comment: "For VoiceOver: where a range in a chart ends") }
}

// MARK: - Value range

/// Fixed-width bins as columns: the shape of the data, without a count axis.
/// The bins cover the middle of the data (`TypeProfile.Histogram.belowCount`
/// and `aboveCount` are what they leave out), so the axis is the histogram's
/// bounds, never min…max.
struct HistogramChart: View {
    let histogram: TypeProfile.Histogram
    let unit: String?
    let color: Color
    @State private var selection: Double?
    /// The touched bin in words, for the card's title.
    @Binding var readout: String?

    private struct Bin: Identifiable {
        let id: Int
        let lower: Double
        let upper: Double
        let count: Int
    }

    private var bins: [Bin] {
        let width = (histogram.upperBound - histogram.lowerBound) / Double(max(histogram.binCount, 1))
        return histogram.counts.enumerated().map { index, count in
            Bin(
                id: index,
                lower: histogram.lowerBound + Double(index) * width,
                upper: histogram.lowerBound + Double(index + 1) * width,
                count: count)
        }
    }

    private var selectedBin: Bin? {
        guard let selection else { return nil }
        return bins.first { selection >= $0.lower && selection < $0.upper }
            ?? (selection == histogram.upperBound ? bins.last : nil)
    }

    private var computedReadout: String? {
        guard let bin = selectedBin else { return nil }
        let range = String(
            localized: "\(formatValue(bin.lower)) to \(withUnit(bin.upper))",
            comment: "A range of values; the second one may have a unit after it")
        return "\(range) · \(String(localized: "\(bin.count) readings"))"
    }

    private func withUnit(_ value: Double) -> String {
        formatValue(value) + (unit.map { " \($0)" } ?? "")
    }

    private static let labelWidth: CGFloat = 64

    /// A label is centred under its mark, so one at the very edge of the plot
    /// would hang off the card.
    private func hasRoom(_ value: Double) -> Bool {
        let margin = (histogram.upperBound - histogram.lowerBound) * 0.05
        return value >= histogram.lowerBound + margin && value <= histogram.upperBound - margin
    }

    var body: some View {
        Chart(bins) { bin in
            // A rectangle from zero, not a BarMark with xStart/xEnd —
            // that one is an interval bar floating at y.
            RectangleMark(
                xStart: .value(ChartLabel.from, bin.lower), xEnd: .value(ChartLabel.to, bin.upper),
                yStart: .value("Readings", 0), yEnd: .value("Readings", bin.count))
            .foregroundStyle(selectedBin == nil || selectedBin?.id == bin.id ? color : color.opacity(0.4))
        }
        .chartXSelection(value: $selection)
        .onChange(of: selection) { readout = computedReadout }
        .chartXScale(domain: histogram.lowerBound...max(histogram.upperBound, histogram.lowerBound.nextUp))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { value in
                if let number = value.as(Double.self), hasRoom(number) {
                    AxisGridLine()
                    // The axis starts a label at its mark whatever the anchor,
                    // so centre the text in a box that starts half its width
                    // before. The boxes may overlap; the numbers do not.
                    AxisValueLabel(collisionResolution: .disabled, horizontalSpacing: -Self.labelWidth / 2) {
                        Text(formatValue(number)).frame(width: Self.labelWidth)
                    }
                }
            }
        }
        .chartYAxis(.hidden)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(height: 140)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        guard let peak = bins.max(by: { $0.count < $1.count }) else { return String(localized: "Empty histogram") }
        let outside = histogram.belowCount + histogram.aboveCount
        let shape = String(
            localized: "Value histogram, \(bins.count) bins from \(formatValue(histogram.lowerBound)) to \(withUnit(histogram.upperBound)); most readings between \(formatValue(peak.lower)) and \(formatValue(peak.upper))",
            comment: "For VoiceOver: the number of bars, the range they cover, and the range of the tallest one")
        return outside > 0
            ? "\(shape); \(String(localized: "\(outside) readings outside the axis", comment: "For VoiceOver: readings the chart leaves out"))"
            : shape
    }
}

// MARK: - Label shares

/// One bar per label, drawn as list rows rather than a plotted axis: the
/// label and its number on one line, a proportional bar under them. Every row gets the
/// full width for its text, so nothing truncates at any Dynamic Type size,
/// and a row with nothing in it is drawn as an empty track rather than
/// dropped — a category type shows every value HealthKit defines.
struct ShareBars: View {
    struct Row: Identifiable {
        let id: String
        let label: String
        /// The bar's length, relative to the largest row.
        let measure: Double
        /// The number beside the label: a count, a duration, both.
        let measureText: String

        init(id: String? = nil, label: String, measure: Double, measureText: String) {
            self.id = id ?? label
            self.label = label
            self.measure = measure
            self.measureText = measureText
        }
    }

    let rows: [Row]
    let color: Color
    /// What a full bar stands for: the whole, for rows labelled in percent.
    /// Nil makes the largest row span the card.
    var whole: Double?

    private var denominator: Double {
        max(whole ?? rows.map(\.measure).max() ?? 1, .leastNonzeroMagnitude)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(row.label)
                            .font(.subheadline.weight(.medium))
                            .fixedSize(horizontal: false, vertical: true)
                            .foregroundStyle(row.measure > 0 ? .primary : .secondary)
                        Spacer(minLength: 8)
                        Text(row.measureText)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    Bar(fraction: row.measure / denominator, color: color)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(row.measureText.isEmpty ? row.label : "\(row.label): \(row.measureText)")
            }
        }
        .padding(.vertical, 2)
    }

    private struct Bar: View {
        let fraction: Double
        let color: Color

        var body: some View {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.12))
                    if fraction > 0 {
                        // At least a dot, so a tiny share is not invisible.
                        Capsule()
                            .fill(color)
                            .frame(width: max(8, geometry.size.width * min(fraction, 1)))
                    }
                }
            }
            .frame(height: 8)
        }
    }
}

/// A duration the way the type pages say it: "7 h 20 min", "3 d 4 h", "45 s".
func durationString(_ seconds: TimeInterval) -> String {
    if seconds < 60 { return ShortTime.seconds(seconds.fixed()) }
    let formatter = DateComponentsFormatter()
    // It writes in the language of its calendar.
    var calendar = Calendar.current
    calendar.locale = AppLanguage.locale
    formatter.calendar = calendar
    formatter.allowedUnits = seconds >= 86_400 ? [.day, .hour] : [.hour, .minute]
    formatter.maximumUnitCount = 2
    formatter.unitsStyle = .abbreviated
    return formatter.string(from: seconds) ?? ""
}

/// The dates under a chart: fewer of them where a day and its month are long,
/// such as "26 Jumada II" in Arabic, so that they do not touch.
@MainActor enum ChartDates {
    static var areWide: Bool { areWide(in: AppLanguage.locale) }

    static func areWide(in locale: Locale, calendar: Calendar = .current) -> Bool {
        let font = UIFont.preferredFont(forTextStyle: .caption2)
        let style = Date.FormatStyle(locale: locale, calendar: calendar).month(.abbreviated).day()
        return (0..<12).contains { month in
            let day = calendar.date(byAdding: .month, value: -month, to: Date()) ?? Date()
            let text = style.format(day) as NSString
            return text.size(withAttributes: [.font: font]).width > 56
        }
    }

    static var marks: AxisMarkValues { areWide ? .automatic(desiredCount: 2) : .automatic }
}

// MARK: - Readings over time

/// The spans the readings card offers. A profile covers the past
/// year (`ExploreModel.profileOptions`), so a year is the most it can show.
enum TimeWindow: String, CaseIterable, Identifiable {
    case month = "30 d"
    case year = "1 y"

    var id: String { rawValue }

    /// The raw value in the phone's language.
    var title: String {
        switch self {
        case .month: String(localized: "30 d", comment: "30 days: a segment to pick, very short")
        case .year: String(localized: "1 y", comment: "1 year: a segment to pick, very short")
        }
    }

    var seconds: TimeInterval {
        switch self {
        case .month: 30 * 86_400
        case .year: 365 * 86_400
        }
    }
}

/// Readings over time as columns: a bar a day for 30 days, scrolling back
/// through the year, or a bar a week for the whole year (a bar a day over
/// a year is a row of hairlines). The axis is marked for the window with no more labels than
/// fit side by side: every seven days back from the newest, "Sep 23" beside
/// the mark, for 30 days; each month's letter under its middle for the
/// year, with January labelled by its year instead.
struct DailyCountsChart: View {
    let dailyCounts: [TypeProfile.DailyCount]
    let window: TimeWindow
    let color: Color
    @State private var selection: Date?
    @State private var scrollPosition = Date()
    @Binding var readout: String?

    /// The bar width: a day, or a week for the year.
    private var grain: Calendar.Component { window == .year ? .weekOfYear : .day }

    private var buckets: [TypeProfile.DailyCount] {
        let grain = grain
        guard grain != .day else { return dailyCounts }
        let calendar = Calendar.current
        var sums: [Date: Int] = [:]
        for entry in dailyCounts {
            let key = calendar.dateInterval(of: grain, for: entry.day)?.start ?? entry.day
            sums[key, default: 0] += entry.count
        }
        return sums.keys.sorted().map { TypeProfile.DailyCount(day: $0, count: sums[$0] ?? 0) }
    }

    /// What the chart spans: through the close of the newest day (30 d) or
    /// month (1 y), so it opens on the newest data with its trailing edge on
    /// a boundary, and at least a window long, so a short history sits at the
    /// right of an empty window instead of being stretched across it.
    private func domain(of buckets: [TypeProfile.DailyCount]) -> ClosedRange<Date>? {
        guard let first = buckets.first?.day, let last = dailyCounts.last?.day else { return nil }
        let end = Calendar.current.dateInterval(of: window == .year ? .month : .day, for: last)?.end ?? last
        return min(first, end.addingTimeInterval(-window.seconds))...end
    }

    /// The grid lines across `range`: every seven days back from its end
    /// (so the newest mark has a week of room for its label rather than
    /// hanging it off the edge), or every month start.
    private func ticks(over range: ClosedRange<Date>) -> [Date] {
        let calendar = Calendar.current
        var result: [Date] = []
        if window == .month {
            var date = calendar.date(byAdding: .day, value: -7, to: range.upperBound)
            while let current = date, current >= range.lowerBound {
                result.append(current)
                date = calendar.date(byAdding: .day, value: -7, to: current)
            }
            return result.reversed()
        }
        var date = calendar.dateInterval(of: .month, for: range.lowerBound)?.start
        while let current = date, current < range.upperBound {
            if current >= range.lowerBound { result.append(current) }
            date = calendar.date(byAdding: .month, value: 1, to: current)
        }
        return result
    }

    /// The middle of the month that starts at `start`.
    private static func midMonth(_ start: Date) -> Date {
        guard let month = Calendar.current.dateInterval(of: .month, for: start) else { return start }
        return month.start.addingTimeInterval(month.duration / 2)
    }

    private func tickLabel(_ date: Date) -> String {
        if window == .month { return date.shown(.dateTime.month(.abbreviated).day()) }
        return Calendar.current.component(.month, from: date) == 1
            ? date.shown(.dateTime.year()) : date.shown(.dateTime.month(.narrow))
    }

    private var selected: TypeProfile.DailyCount? {
        guard let selection else { return nil }
        let calendar = Calendar.current
        return buckets.first { calendar.isDate($0.day, equalTo: selection, toGranularity: grain) }
    }

    private var computedReadout: String? {
        guard let selected else { return nil }
        let date = selected.day.shown(date: .abbreviated, time: .omitted)
        let when = window == .year ? String(localized: "Week of \(date)", comment: "The date the week starts on") : date
        return "\(when) · \(String(localized: "\(selected.count) readings"))"
    }

    var body: some View {
        let buckets = buckets
        let domain = domain(of: buckets)
        let ticks = domain.map { self.ticks(over: $0) } ?? []
        // A month's label sits under the middle of its month; a week's starts
        // at its mark. (Not `AxisValueLabel(centered:)`: it centres between a
        // mark and the next, and the newest month has no next.)
        let labels = window == .year ? ticks.map(Self.midMonth) : ticks
        Chart(buckets, id: \.day) { entry in
            BarMark(
                x: .value("Date", entry.day, unit: grain),
                y: .value("Samples", entry.count))
            .foregroundStyle(
                selected == nil || selected?.day == entry.day ? color : color.opacity(0.4))
        }
        .chartXSelection(value: $selection)
        .onChange(of: selection) { readout = computedReadout }
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine()
                AxisValueLabel(format: IntegerFormatStyle<Int>.number.notation(.compactName))
            }
        }
        .chartXAxis {
            AxisMarks(values: ticks) { _ in
                AxisGridLine()
            }
            AxisMarks(values: window == .month && ChartDates.areWide
                ? labels.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element) : labels) { value in
                // Greedy drops a label that would run into its neighbour,
                // which the largest text sizes can still make happen.
                AxisValueLabel(anchor: window == .year ? .top : .topLeading, collisionResolution: .greedy) {
                    if let date = value.as(Date.self) {
                        Text(tickLabel(date))
                    }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(height: 200)
        .modifier(WindowScroll(window: window, domain: domain, position: $scrollPosition))
        .accessibilityLabel(accessibilityText)
        .onAppear { showNewest() }
        .onChange(of: window) { showNewest() }
    }

    /// Land on the newest data, not on the oldest.
    private func showNewest() {
        if let end = domain(of: buckets)?.upperBound {
            scrollPosition = end.addingTimeInterval(-window.seconds)
        }
    }

    private var accessibilityText: String {
        let total = dailyCounts.reduce(0) { $0 + $1.count }
        return String(localized: "Readings over time: \(total) readings across \(dailyCounts.count) days", comment: "For VoiceOver")
    }

    /// The 30 d window scrolls back through the year; the year is the whole
    /// analysis and fits. No `chartScrollTargetBehavior`: snapping to month
    /// starts opened a window a month short of the newest data.
    private struct WindowScroll: ViewModifier {
        let window: TimeWindow
        let domain: ClosedRange<Date>?
        @Binding var position: Date

        func body(content: Content) -> some View {
            if let domain, window == .month {
                content
                    .chartXScale(domain: domain)
                    .chartScrollableAxes(.horizontal)
                    .chartXVisibleDomain(length: window.seconds)
                    .chartScrollPosition(x: $position)
            } else if let domain {
                content.chartXScale(domain: domain)
            } else {
                content
            }
        }
    }
}

// MARK: - Aggregate preview

/// The buckets a configured series would produce: a line for the discrete
/// functions, columns for the cumulative ones (a sum is an amount per
/// bucket; an average is a level).
struct AggregatePreviewChart: View {
    let buckets: [HealthExplorer.AggregateBucket]
    let function: AggregateFunction
    let unit: String?
    /// False when the card already says the unit beside its title.
    var showsUnit = true
    /// Where the window the person picked begins. The buckets can start later
    /// (limited Health history), and the chart still shows the whole window.
    var windowStart: Date?
    let color: Color
    @State private var selection: Date?
    @Binding var readout: String?

    private var isColumn: Bool { function == .sum || function == .duration }

    /// Whether to put a dot on every value of a line. A line needs two values,
    /// so one on its own (a month with a single weigh-in) would leave the chart
    /// empty, and across long gaps only the dots say which days were measured.
    static func marksEachValue(in buckets: [HealthExplorer.AggregateBucket]) -> Bool {
        let count = buckets.filter { $0.value != nil }.count
        return count == 1 || (1...60).contains(count) && count * 2 <= buckets.count
    }

    private var selected: HealthExplorer.AggregateBucket? {
        guard let selection else { return nil }
        return buckets.first { selection >= $0.start && selection < $0.end }
    }

    private var computedReadout: String? {
        guard let selected else { return nil }
        // A bucket of a day or more starts at midnight, which says nothing.
        let hasTime = selected.end.timeIntervalSince(selected.start) < 82_800
        let when = selected.start.shown(date: .abbreviated, time: hasTime ? .shortened : .omitted)
        guard let value = selected.value else { return "\(when) · \(String(localized: "no data", comment: "After a date: nothing was recorded then"))" }
        return "\(when) · \(formatValue(value))" + (unit.map { " \($0)" } ?? "")
    }

    var body: some View {
        let marksEachValue = !isColumn && Self.marksEachValue(in: buckets)
        Chart {
            ForEach(Array(buckets.enumerated()), id: \.offset) { _, bucket in
                if let value = bucket.value {
                    if isColumn {
                        column(bucket, value: value)
                    } else {
                        line(bucket, value: value)
                    }
                    if marksEachValue {
                        PointMark(x: .value("Time", bucket.start), y: .value(function.displayName, value))
                            .foregroundStyle(color)
                            .symbolSize(36)
                    }
                }
            }
            if let selected, let value = selected.value {
                if isColumn {
                    RuleMark(x: .value("Time", selected.start))
                        .foregroundStyle(.secondary.opacity(0.4))
                } else {
                    RuleMark(x: .value("Time", selected.start))
                        .foregroundStyle(.secondary.opacity(0.4))
                    PointMark(x: .value("Time", selected.start), y: .value(function.displayName, value))
                        .foregroundStyle(color)
                        .symbolSize(64)
                }
            }
        }
        .chartXSelection(value: $selection)
        .onChange(of: selection) { readout = computedReadout }
        .chartXScale(domain: timeDomain)
        .chartYScale(domain: valueDomain)
        .chartYAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text(formatValue(number))
                    }
                }
            }
        }
        // Dates without grid lines: the last one has no room for its label,
        // and a line with no date under it reads as a mistake.
        .chartXAxis { AxisMarks(values: ChartDates.marks) { _ in AxisValueLabel() } }
        .modifier(UnitLabel(unit: showsUnit ? unit : nil))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(height: 200)
        .accessibilityLabel(accessibilityText)
    }

    /// An empty axis label still takes a line's height above the plot.
    private struct UnitLabel: ViewModifier {
        let unit: String?

        func body(content: Content) -> some View {
            if let unit { content.chartYAxisLabel(unit) } else { content }
        }
    }

    /// The whole window, not only the part between its first and last value.
    private var timeDomain: ClosedRange<Date> {
        let first = buckets.first?.start ?? .now
        return min(windowStart ?? first, first)...max(buckets.last?.end ?? first, first)
    }

    /// A level (average, min, max) reads better on a scale that fits it; an
    /// amount per bucket (sum, duration) must start at zero.
    private var valueDomain: ClosedRange<Double> {
        let values = buckets.compactMap(\.value)
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let padding = high > low ? (high - low) * 0.15 : max(abs(high) * 0.1, 1)
        guard isColumn else {
            // Never below zero for data that is not.
            return (low >= 0 ? max(low - padding, 0) : low - padding)...(high + padding)
        }
        return min(low, 0)...(high > 0 ? high * 1.05 : 1)
    }

    /// An amount per bucket, from zero up, as wide as its bucket. (A
    /// `BarMark` given an x range and a `y` draws a thin bar floating at the
    /// value, not a column.)
    @ChartContentBuilder
    private func column(_ bucket: HealthExplorer.AggregateBucket, value: Double) -> some ChartContent {
        let name = function.displayName
        // A tenth of the bucket off each side, so neighbours do not merge.
        let inset = bucket.end.timeIntervalSince(bucket.start) * 0.1
        RectangleMark(
            xStart: .value(ChartLabel.from, bucket.start.addingTimeInterval(inset)),
            xEnd: .value(ChartLabel.to, bucket.end.addingTimeInterval(-inset)),
            yStart: .value(name, 0), yEnd: .value(name, value))
        .foregroundStyle(selected == nil || selected?.start == bucket.start ? color : color.opacity(0.4))
    }

    /// A level: the line and the wash under it.
    @ChartContentBuilder
    private func line(_ bucket: HealthExplorer.AggregateBucket, value: Double) -> some ChartContent {
        let name = function.displayName
        AreaMark(
            x: .value("Time", bucket.start),
            yStart: .value(name, valueDomain.lowerBound), yEnd: .value(name, value))
            .foregroundStyle(
                LinearGradient(
                    colors: [color.opacity(0.25), color.opacity(0.02)],
                    startPoint: .top, endPoint: .bottom))
            .interpolationMethod(.monotone)
        LineMark(x: .value("Time", bucket.start), y: .value(name, value))
            .foregroundStyle(color)
            .lineStyle(StrokeStyle(lineWidth: 2))
            .interpolationMethod(.monotone)
    }

    private var accessibilityText: String {
        let values = buckets.compactMap(\.value)
        guard let low = values.min(), let high = values.max() else {
            return String(localized: "\(function.displayName): no data in this window", comment: "For VoiceOver: a chart of, for example, Average")
        }
        let highest = formatValue(high) + (unit.map { " \($0)" } ?? "")
        return [
            String(
                localized: "\(function.displayName) over \(buckets.count) buckets, from \(formatValue(low)) to \(highest)",
                comment: "For VoiceOver: a chart of, for example, Average; how many intervals it has, its lowest and highest value"),
            String(localized: "\(buckets.count - values.count) empty", comment: "For VoiceOver: how many of the chart’s intervals have no data"),
        ].joinedByCommas
    }
}

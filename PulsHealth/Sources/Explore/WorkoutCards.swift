import Charts
import PulsHealthSync
import SwiftUI

// The cards of a workout's page, one per thing recorded. Each is left out when
// its workout has nothing to put in it.

/// The page scrolls under its map, which a `List` cannot; its cards look like
/// the inset sections everywhere else.
struct WorkoutCard<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content

    private var radius: CGFloat { if #available(iOS 26.0, *) { 26 } else { 12 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title { Text(title).font(.headline).accessibilityAddTraits(.isHeader) }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

extension Color {
    /// A type's colour for its numbers: the same one in the dark, and dark
    /// enough to read on white.
    var forNumbers: Color {
        let own = UIColor(self)
        return Color(uiColor: UIColor { traits in
            let color = own.resolvedColor(with: traits)
            guard traits.userInterfaceStyle != .dark else { return color }
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
            color.getRed(&red, green: &green, blue: &blue, alpha: nil)
            return UIColor(red: red * 0.72, green: green * 0.72, blue: blue * 0.72, alpha: 1)
        })
    }
}

enum WorkoutClock {
    /// "42:07", or "1:12:30" from an hour on.
    static func text(_ seconds: TimeInterval) -> String {
        let time = Duration.seconds(seconds.rounded())
        return seconds.rounded() < 3_600
            ? time.shown(.time(pattern: .minuteSecond)) : time.shown(.time(pattern: .hourMinuteSecond))
    }
}

/// Lowest to highest heart rate in small steps, then the time in each zone.
struct WorkoutHeartRateCard: View {
    let contents: WorkoutContents

    static let type = "HKQuantityTypeIdentifierHeartRate"
    private static let zoneColors: [Color] = [.blue, .teal, .green, .orange, .pink]

    var body: some View {
        let start = contents.sample.start, end = contents.sample.end
        let spans = contents.points(Self.type).spans(80, from: start, to: end)
        if spans.count > 1 {
            WorkoutCard(title: HealthTypeCatalog.localizedName(for: Self.type)) {
                HeartRateBars(spans: spans, start: start, end: end)
                    .accessibilityLabel("Heart rate during the workout")
                if contents.zones.contains(where: { $0.duration > 0 }) {
                    Divider()
                    zones(contents.zones)
                }
            }
        }
    }

    private func zones(_ zones: [WorkoutZone]) -> some View {
        let longest = zones.map(\.duration).max() ?? 1
        return Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
            ForEach(zones.indices, id: \.self) { index in
                let zone = zones[index], color = Self.zoneColors[min(index * Self.zoneColors.count / zones.count, 4)]
                GridRow {
                    Text("Zone \(index + 1)", comment: "A heart rate zone; the placeholder is its number")
                        .foregroundStyle(color.forNumbers)
                    GeometryReader { space in
                        Capsule().fill(zone.duration > 0 ? color : Color(.systemFill))
                            .frame(width: max(8, space.size.width * zone.duration / longest), height: 8)
                            .frame(maxHeight: .infinity)
                    }
                    .accessibilityHidden(true)
                    Text(WorkoutClock.text(zone.duration)).gridColumnAlignment(.trailing)
                        .foregroundStyle(zone.duration > 0 ? .primary : .secondary)
                    Text(Self.range(zone)).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.subheadline.monospacedDigit())
    }

    /// Whole beats that do not overlap: "<128", "128–140", "167+".
    private static func range(_ zone: WorkoutZone) -> String {
        let lower = zone.lower.map { Int($0.rounded(.up)) }, upper = zone.upper.map { Int($0.rounded(.up)) }
        return switch (lower, upper) {
        case (nil, let upper?): "<\(upper.shown())"
        case (let lower?, let upper?): "\(lower.shown())–\((upper - 1).shown())"
        case (let lower?, nil): "\(lower.shown())+"
        case (nil, nil): ""
        }
    }
}

/// How the heart settled in the minutes after the end.
struct WorkoutRecoveryCard: View {
    let contents: WorkoutContents

    var body: some View {
        let end = contents.sample.end
        let spans = contents.recovery.spans(36, from: end, to: end.addingTimeInterval(WorkoutContents.recoveryTime))
        if spans.count > 2 {
            WorkoutCard(title: String(localized: "Heart rate after the workout")) {
                HeartRateBars(spans: spans, start: end, end: end.addingTimeInterval(WorkoutContents.recoveryTime), width: 5)
                    .accessibilityHidden(true)
                StatRow {
                    ForEach(0..<3, id: \.self) { minute in
                        if let beats = beats(after: minute) {
                            StatTile(
                                label: minute == 0
                                    ? String(localized: "At the end", comment: "Heart rate when the workout ended")
                                    : String(localized: "After \(minute) min", comment: "Heart rate this many minutes after the workout"),
                                value: formatValue(beats.rounded()),
                                unit: HealthTypeCatalog.descriptor(for: WorkoutHeartRateCard.type)?.plainUnit)
                        }
                    }
                }
            }
        }
    }

    /// The reading closest to that minute, unless none is near.
    private func beats(after minute: Int) -> Double? {
        let time = contents.sample.end.addingTimeInterval(Double(minute) * 60)
        return contents.recovery.map { (abs($0.t.timeIntervalSince(time)), $0.value) }
            .filter { $0.0 <= 20 }.min { $0.0 < $1.0 }?.1
    }
}

private struct HeartRateBars: View {
    let spans: [ReadingSpan]
    let start: Date
    let end: Date
    var width: CGFloat = 3

    var body: some View {
        // A single reading is a dot, not nothing.
        let least = max((spans.map(\.high).max() ?? 0) - (spans.map(\.low).min() ?? 0), 10) / 30
        Chart(spans, id: \.t) { span in
            BarMark(
                x: .value("Time", span.t.timeIntervalSince(start) / 60),
                yStart: .value("Heart rate", span.low - least), yEnd: .value("Heart rate", span.high + least),
                width: .fixed(width))
            .foregroundStyle(HealthTypeDescriptor.Group.heart.color)
            .clipShape(Capsule())
        }
        .chartXScale(domain: 0...end.timeIntervalSince(start) / 60)
        .chartYScale(domain: .automatic(includesZero: false))
        .minutesAxis(to: end.timeIntervalSince(start) / 60)
        .frame(height: 160)
    }
}

/// Pace or speed, elevation, power or cadence over the workout.
struct WorkoutCurveCard: View {
    struct Curve: Identifiable {
        let title: String
        let summary: String?
        let color: Color
        /// Minutes since the start, and the value.
        let points: [(minute: Double, value: Double)]
        let label: (Double) -> String
        var fills = false
        /// Where the axis has its marks, when round values would be odd ones here.
        var marks: ((_ low: Double, _ high: Double) -> [Double])?
        var id: String { title }
    }

    let curve: Curve
    let minutes: Double

    var body: some View {
        let values = curve.points.map(\.value).sorted()
        // A few stops at crossings must not flatten the rest of the line.
        let low = curve.marks == nil ? values[values.count / 50] : max(values[values.count / 20], values[values.count / 2] * 0.7)
        let high = values[values.count - 1 - values.count / 100]
        let margin = max((high - low) * 0.1, 0.01)
        let floor = low - margin, ceiling = high + margin
        WorkoutCard {
            HStack(alignment: .firstTextBaseline) {
                Text(curve.title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if let summary = curve.summary {
                    Text(summary).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            Chart(curve.points, id: \.minute) { point in
                let value = min(max(point.value, floor), ceiling)
                if curve.fills {
                    AreaMark(x: .value("Time", point.minute), yStart: .value("Lowest", floor), yEnd: .value("Value", value))
                        .foregroundStyle(curve.color.opacity(0.25))
                }
                LineMark(x: .value("Time", point.minute), y: .value("Value", value))
                    .foregroundStyle(curve.color)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
            }
            .chartXScale(domain: 0...minutes)
            .chartYScale(domain: floor...ceiling)
            .chartYAxis {
                if let marks = curve.marks {
                    AxisMarks(values: marks(floor, ceiling)) { axisMark($0) }
                } else {
                    AxisMarks(values: .automatic(desiredCount: 4)) { axisMark($0) }
                }
            }
            .minutesAxis(to: minutes)
            .frame(height: 140)
            .accessibilityLabel(curve.title)
        }
    }

    @AxisMarkBuilder private func axisMark(_ value: AxisValue) -> some AxisMark {
        AxisGridLine()
        AxisValueLabel { if let number = value.as(Double.self) { Text(curve.label(number)) } }
    }
}

private extension View {
    func minutesAxis(to end: Double) -> some View { modifier(MinutesAxis(end: end)) }
}

private struct MinutesAxis: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let end: Double

    func body(content: Content) -> some View {
        content
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine()
                    // Beside its line; one near the end has no room there, and on
                    // its other side it would run into the label before it.
                    if let minutes = value.as(Double.self), minutes <= end * 0.88 {
                        AxisValueLabel(anchor: .topLeading) {
                            Text(ShortTime.minutes(formatValue(minutes)))
                        }
                    }
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            // Drawn anew, or the axis keeps the colours of the other appearance.
            .id(colorScheme)
    }
}

/// A kilometer or mile to a row, with a bar that is longer the faster it was.
struct WorkoutSplitsCard: View {
    let splits: [WorkoutSplit]
    /// Units in a full split, and the unit.
    let step: Double
    let unit: DisplayUnit
    /// Pace on foot, speed on a bike.
    let rate: (_ metersPerSecond: Double) -> String
    let rateTitle: String

    var body: some View {
        let speeds = splits.map { $0.duration > 0 ? $0.meters / $0.duration : 0 }
        let fastest = max(speeds.max() ?? 0, 0.01)
        WorkoutCard(title: String(localized: "Splits", comment: "Title over the time of each kilometer or mile")) {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 9) {
                GridRow {
                    Text(verbatim: unit.label ?? "")
                    Text(rateTitle).gridCellColumns(2)
                    Text(HealthTypeCatalog.localizedName(for: WorkoutHeartRateCard.type))
                        .gridColumnAlignment(.trailing).lineLimit(1)
                }
                .font(.caption).foregroundStyle(.secondary)
                ForEach(splits.indices, id: \.self) { index in
                    let split = splits[index], isFull = index < splits.count - 1 || split.meters > unitMeters * step * 0.995
                    GridRow {
                        Text(formatValue(isFull ? Double(index + 1) * step : unit.value(split.meters)))
                            .foregroundStyle(.secondary)
                        Text(rate(speeds[index])).foregroundStyle(HealthTypeDescriptor.Group.workouts.color.forNumbers)
                        GeometryReader { space in
                            Capsule().fill(HealthTypeDescriptor.Group.workouts.color.opacity(speeds[index] == fastest ? 1 : 0.45))
                                .frame(width: space.size.width * speeds[index] / fastest, height: 8)
                                .frame(maxHeight: .infinity)
                        }
                        .accessibilityHidden(true)
                        Text(split.heartRate.map { formatValue($0.rounded()) } ?? "–")
                            .foregroundStyle(HealthTypeDescriptor.Group.heart.color.forNumbers)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.subheadline.monospacedDigit())
        }
    }

    private var unitMeters: Double { 1 / unit.factor }
}

enum WorkoutSymbol {
    /// The figure iOS has for an activity, or one that says no sport.
    static func name(for activity: String) -> String {
        let special = [
            "running": "figure.run", "walking": "figure.walk", "cycling": "figure.outdoor.cycle", "hiking": "figure.hiking",
            "swimming": "figure.pool.swim", "functional_strength_training": "figure.strengthtraining.functional",
            "traditional_strength_training": "figure.strengthtraining.traditional", "hiit": "figure.highintensity.intervaltraining",
            "stairs": "figure.stairs", "stair_climbing": "figure.stair.stepper", "rowing": "figure.rower",
            "elliptical": "figure.elliptical", "soccer": "figure.outdoor.soccer", "dance": "figure.dance",
            "paddle_sports": "oar.2.crossed", "surfing_sports": "figure.surfing", "swim_bike_run": "figure.run",
        ]
        // The others mostly carry the name itself: "core_training", "yoga", "table_tennis".
        let own = ["figure." + activity.replacingOccurrences(of: "_", with: "."), "figure." + activity.replacingOccurrences(of: "_", with: "")]
        return special[activity] ?? own.first { UIImage(systemName: $0) != nil } ?? "figure.mixed.cardio"
    }
}

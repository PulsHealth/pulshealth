import Charts
import PulsHealthSync
import SwiftUI

/// Both numbers of a blood pressure in one chart: a bar from diastolic to
/// systolic for each day, or over the year for each week's average.
struct BloodPressureSection: View {
    static let systolic = "HKQuantityTypeIdentifierBloodPressureSystolic"
    static let diastolic = "HKQuantityTypeIdentifierBloodPressureDiastolic"
    static func covers(_ identifier: String) -> Bool { identifier == systolic || identifier == diastolic }

    let readings: [BloodPressureReading]
    let color: Color
    @State private var window: TimeWindow = .month
    @State private var selection: Date?

    private struct Bar: Identifiable {
        let interval: DateInterval
        let systolic: Double
        let diastolic: Double
        var id: Date { interval.start }
    }

    private func bars(_ readings: [BloodPressureReading]) -> [Bar] {
        Dictionary(grouping: readings) { window.bucket(of: $0.date) }.sorted { $0.key < $1.key }.map {
            Bar(interval: $0.key, systolic: Self.mean($0.value, \.systolic), diastolic: Self.mean($0.value, \.diastolic))
        }
    }

    private static func mean(_ readings: [BloodPressureReading], _ value: (BloodPressureReading) -> Double) -> Double {
        readings.map(value).reduce(0, +) / Double(max(readings.count, 1))
    }

    /// As it is said: "118/76".
    static func text(_ systolic: Double, _ diastolic: Double) -> String {
        "\(formatValue(systolic.rounded()))/\(formatValue(diastolic.rounded()))"
    }

    var body: some View {
        let shown = readings.filter { $0.date >= window.range.lowerBound }
        let bars = bars(shown)
        let selected = selection.flatMap { date in bars.first { $0.interval.start == window.bucket(of: date).start } }
        CardSection(
            selected.map { "\(window.label($0.interval.start)) · \(Self.text($0.systolic, $0.diastolic))" }
                ?? (window == .month ? String(localized: "Daily average") : String(localized: "Weekly average")),
            subtitle: String(localized: "mmHg, systolic over diastolic", comment: "The unit, then the order of the two numbers in 118/76")
        ) {
            WindowPicker(window: $window)
            if bars.isEmpty {
                Text("None", comment: "No blood pressure readings in the shown period").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 200)
            } else {
                chart(bars, selected: selected)
                Divider()
                StatRow {
                    if let latest = readings.last {
                        StatTile(label: String(localized: "Latest", comment: "The newest blood pressure reading"), value: Self.text(latest.systolic, latest.diastolic))
                    }
                    StatTile(
                        label: String(localized: "Average"), value: Self.text(Self.mean(shown, \.systolic), Self.mean(shown, \.diastolic)))
                }
            }
        }
    }

    private func chart(_ bars: [Bar], selected: Bar?) -> some View {
        let low = (bars.map(\.diastolic).min() ?? 60) - 10
        let high = (bars.map(\.systolic).max() ?? 140) + 10
        return Chart(bars) { bar in
            let inset = bar.interval.duration * 0.22
            RectangleMark(
                xStart: .value("From", bar.interval.start.addingTimeInterval(inset)),
                xEnd: .value("To", bar.interval.end.addingTimeInterval(-inset)),
                yStart: .value("Diastolic", bar.diastolic), yEnd: .value("Systolic", bar.systolic))
            .clipShape(Capsule())
            .foregroundStyle(selected == nil || selected?.id == bar.id ? color : color.opacity(0.4))
        }
        .chartXSelection(value: $selection)
        .chartXScale(domain: window.range)
        .chartYScale(domain: low...high)
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 5)) }
        .chartXAxis { AxisMarks(values: ChartDates.marks) { _ in AxisValueLabel() } }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(height: 220)
        .accessibilityLabel(window == .month ? String(localized: "Blood pressure over 30 days") : String(localized: "Blood pressure over a year"))
    }
}

#if DEBUG
extension ExploreFixtures {
    static var bloodPressure: [BloodPressureReading] {
        (0..<ExploreModel.lookbackDays).reversed()
            .filter { $0 == 0 || SampleYear.wander($0, "cuff forgotten") < 1 }
            .map { offset in
                let up = SampleYear.wander(offset, "systolic")
                let other = SampleYear.wander(offset, "diastolic")
                return BloodPressureReading(
                    date: daysAgo(offset).addingTimeInterval(offset == 0 ? 60 : (7.5 + 0.4 * other) * 3_600),
                    systolic: (119 + 5.5 * up).rounded(), diastolic: (77 + 2.6 * up + 2.4 * other).rounded())
            }
    }
}
#endif

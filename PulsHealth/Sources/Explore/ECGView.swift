import PulsHealthSync
import SwiftUI

/// The ECG page's own card: the newest recordings, each with the result the
/// ECG app gave it, in Apple's words. PulsHealth adds no reading of its own.
struct ECGSection: View {
    let recordings: [ECGReading]

    var body: some View {
        RecentReadings(
            title: "Recent recordings", subtitle: "Results from Apple’s ECG app",
            rows: recordings.reversed().map { recording in
                RecentReadings.Row(
                    id: recording.id, title: Self.result(recording.classification), detail: recording.date.readingLabel,
                    value: recording.averageHeartRate.map { "\(formatValue($0.rounded())) bpm" })
            })
    }

    static func result(_ classification: String) -> String {
        switch classification {
        case "sinusRhythm": "Sinus Rhythm"
        case "atrialFibrillation": "Atrial Fibrillation"
        case "inconclusiveLowHeartRate": "Inconclusive: Low Heart Rate"
        case "inconclusiveHighHeartRate": "Inconclusive: High Heart Rate"
        case "inconclusivePoorReading": "Inconclusive: Poor Recording"
        case "inconclusiveOther": "Inconclusive"
        case "notSet": "No Result"
        default: TypeKnowledge.humanize(classification)
        }
    }
}

#if DEBUG
extension ExploreFixtures {
    static var ecgs: [ECGReading] {
        (0..<ExploreModel.lookbackDays).reversed().filter { $0 % 12 == 1 }.map { offset in
            ECGReading(
                date: daysAgo(offset).addingTimeInterval(8.2 * 3_600),
                classification: offset % 60 == 25 ? "inconclusivePoorReading" : "sinusRhythm",
                averageHeartRate: 64 + Double(offset * 7 % 19))
        }
    }
}
#endif

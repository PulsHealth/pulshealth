import PulsHealthSync
import SwiftUI

/// The ECG page's own card: the newest recordings, each with the result the
/// ECG app gave it, in Apple's words. PulsHealth adds no reading of its own.
struct ECGSection: View {
    let recordings: [ECGReading]

    var body: some View {
        RecentReadings(
            title: String(localized: "Recent recordings", comment: "Card title: ECG recordings"),
            subtitle: String(localized: "Results from Apple’s ECG app"),
            rows: recordings.reversed().map { recording in
                RecentReadings.Row(
                    id: recording.id, title: Self.result(recording.classification), detail: recording.date.readingLabel,
                    value: recording.averageHeartRate.map {
                        String(localized: "\(formatValue($0.rounded())) bpm", comment: "Heart rate: beats per minute, short")
                    })
            })
    }

    static func result(_ classification: String) -> String {
        switch classification {
        case "sinusRhythm": String(localized: "Sinus Rhythm", comment: "ECG result, in the words of Apple's ECG app")
        case "atrialFibrillation": String(localized: "Atrial Fibrillation", comment: "ECG result, in the words of Apple's ECG app")
        case "inconclusiveLowHeartRate": String(localized: "Inconclusive: Low Heart Rate", comment: "ECG result, in the words of Apple's ECG app")
        case "inconclusiveHighHeartRate": String(localized: "Inconclusive: High Heart Rate", comment: "ECG result, in the words of Apple's ECG app")
        case "inconclusivePoorReading": String(localized: "Inconclusive: Poor Recording", comment: "ECG result, in the words of Apple's ECG app")
        case "inconclusiveOther": String(localized: "Inconclusive", comment: "ECG result, in the words of Apple's ECG app")
        case "notSet": String(localized: "No Result", comment: "ECG result: none was given")
        default: TypeKnowledge.valueName(classification)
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

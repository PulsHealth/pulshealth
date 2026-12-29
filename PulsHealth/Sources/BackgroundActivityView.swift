import SwiftUI
import PulsHealthSync

/// Connections → Activity → Background, the field-study screen: how often the app gets background execution time, when
/// it wakes, and what work it does. ActivityView supplies the diagnostics export.
struct BackgroundActivityView: View {
    @Environment(AppModel.self) private var model

    private var stats: WakeStats { WakeStats(model.wakeRecords) }

    var body: some View {
        List {
            summarySection
            catchupScheduleSection
            triggerBreakdownSection
            recentSection
        }
        // Title, the Log/Background switch and export are ActivityView's.
        .refreshable { await model.refresh() }
    }

    private var catchupScheduleSection: some View {
        let status = model.backgroundScheduleStatus
        return Section("BG Processing safety net") {
            LabeledContent("Request pending", value: status.isPending ? String(localized: "Yes") : String(localized: "No"))
            if let earliest = status.pendingEarliestBeginDate {
                LabeledContent("Earliest requested time") {
                    Text(earliest, format: .dateTime.month().day().hour().minute())
                }
            }
            if let submitted = status.lastSubmittedAt {
                LabeledContent("Last submitted") {
                    Text(submitted, format: .dateTime.month().day().hour().minute())
                }
            }
            if let launched = status.lastLaunchedAt {
                LabeledContent("Last granted by iOS") {
                    Text(launched, format: .dateTime.month().day().hour().minute())
                }
            }
            if let completed = status.lastCompletedAt {
                LabeledContent("Last completion") {
                    Text(completed, format: .dateTime.month().day().hour().minute())
                }
            }
            if let outcome = status.lastOutcome {
                LabeledContent("Last outcome", value: WakeRecord.Outcome(rawValue: outcome)?.label ?? outcome.capitalized)
            }
            if let error = status.lastSubmissionError {
                LabeledContent("Submission error") {
                    Text(error).foregroundStyle(.red).multilineTextAlignment(.trailing)
                }
            }
            Text("“Request pending” means PulsHealth asked iOS for time to catch up. iOS decides whether and when to give it.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var summarySection: some View {
        Section("Overview") {
            LabeledContent(String(localized: "Wakes, last 24h"), value: stats.last24h.shown(.number.grouping(.never)))
            LabeledContent(String(localized: "Wakes, last 7 days"), value: stats.last7d.shown(.number.grouping(.never)))
            LabeledContent(String(localized: "Background wakes, 24h"), value: stats.background24h.shown(.number.grouping(.never)))
            if let gap = stats.medianBackgroundGap {
                LabeledContent("Median between background wakes", value: gap.shortDuration)
            }
            if let last = stats.lastBackgroundWake {
                LabeledContent("Last background wake", value: last.relativeString)
            }
            if stats.cutShort > 0 {
                LabeledContent("Expired / interrupted") {
                    Text(stats.cutShort, format: .number).foregroundStyle(.orange)
                }
            }
            LabeledContent("Samples via wakes", value: stats.totalSamples.compactString)
        }
    }

    @ViewBuilder private var triggerBreakdownSection: some View {
        if !stats.byTrigger.isEmpty {
            Section("By trigger (all time)") {
                ForEach(stats.byTrigger, id: \.trigger) { row in
                    LabeledContent(row.trigger.label) {
                        Text("\(row.count) · \(row.samples.compactString) samples", comment: "How often iOS woke the app, then how many samples that brought. The second number can be short, like 12K")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var recentSection: some View {
        Section("Recent wakes") {
            if model.wakeRecords.isEmpty {
                Text("No wakes recorded yet.").foregroundStyle(.secondary)
            } else {
                ForEach(model.wakeRecords.reversed()) { record in
                    WakeRow(record: record)
                }
            }
        }
    }
}

private struct WakeRow: View {
    let record: WakeRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(record.trigger.label)
                    .font(.caption.bold())
                    .foregroundStyle(record.trigger.isBackground ? Color.purple : Color.blue)
                outcomeBadge
                Spacer()
                Text(record.startedAt, format: .dateTime.month().day().hour().minute())
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            HStack(spacing: 12) {
                Text("\(record.samples.compactString) samples", comment: "The number can be short, like 12K")
                if record.deletions > 0 { Text("\(record.deletions) del", comment: "Deleted samples. Very short, in a narrow row") }
                if let d = record.duration { Text(d.shortDuration) }
                Text(record.bytes.byteString)
            }
            .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                if let gap = record.gapSinceLastWake {
                    Text("after \(gap.shortDuration)", comment: "%@ is the time since the app was last woken, like 12 min")
                }
                if record.lowPowerMode { Label("Low Power", systemImage: "battery.25") }
                if record.thermalState != "nominal" {
                    Label(record.thermalLabel, systemImage: "thermometer.medium")
                }
            }
            .font(.caption2).foregroundStyle(.tertiary)
            if let detail = record.detail, !detail.isEmpty {
                Text(detail).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var outcomeBadge: some View {
        switch record.outcome {
        case .completed:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).imageScale(.small)
        case .running:
            ProgressView().controlSize(.mini)
        case .expired:
            Text("EXPIRED", comment: "Badge, short: iOS ended the time before the work was done").font(.caption2.bold()).foregroundStyle(.orange)
        case .interrupted:
            Text("INTERRUPTED", comment: "Badge, short: the app was closed before the work was done").font(.caption2.bold()).foregroundStyle(.orange)
        case .failed:
            Text("FAILED", comment: "Badge, short: the work failed").font(.caption2.bold()).foregroundStyle(.red)
        case .skippedLocked:
            Text("LOCKED", comment: "Badge, short: skipped, because the iPhone was locked").font(.caption2.bold()).foregroundStyle(.secondary)
        }
    }
}

// What the wake log's values are called on screen. The log and its export keep
// the raw values.

private extension WakeTrigger {
    var label: String {
        switch self {
        case .observer: String(localized: "Observer", comment: "What woke the app: Apple Health had new data")
        case .backgroundProcessing: String(localized: "BG Processing", comment: "What woke the app: a long background task of iOS")
        case .backgroundRefresh: String(localized: "Refresh", comment: "What woke the app: a short background refresh by iOS. Noun")
        case .backgroundContinued: String(localized: "Continued", comment: "What woke the app: a sync the person started goes on in the background")
        case .foreground: String(localized: "Foreground", comment: "Why the app worked: the person opened it")
        case .manual: String(localized: "Manual", comment: "Why the app worked: the person started a sync")
        }
    }
}

private extension WakeRecord.Outcome {
    var label: String {
        switch self {
        case .running: String(localized: "Running", comment: "Outcome of background work: not finished yet")
        case .completed: String(localized: "Completed", comment: "Outcome of background work")
        case .expired: String(localized: "Expired", comment: "Outcome of background work: iOS ended the time before it was done")
        case .failed: String(localized: "Failed", comment: "Outcome of background work")
        case .interrupted: String(localized: "Interrupted", comment: "Outcome of background work: the app was closed before it was done")
        case .skippedLocked: String(localized: "Skipped, iPhone locked", comment: "Outcome of background work: skipped, because the iPhone was locked")
        }
    }
}

private extension WakeRecord {
    var thermalLabel: String {
        switch thermalState {
        case "fair": String(localized: "fair", comment: "How warm the iPhone is: slightly warm")
        case "serious": String(localized: "serious", comment: "How warm the iPhone is: hot")
        case "critical": String(localized: "critical", comment: "How warm the iPhone is: much too hot")
        case "unknown": String(localized: "unknown", comment: "How warm the iPhone is")
        default: thermalState
        }
    }
}

/// On-device rollups of the wake records, so the screen is useful without an
/// export round-trip.
private struct WakeStats {
    let last24h: Int
    let last7d: Int
    let background24h: Int
    let cutShort: Int
    let totalSamples: Int
    let medianBackgroundGap: TimeInterval?
    let lastBackgroundWake: Date?
    let byTrigger: [(trigger: WakeTrigger, count: Int, samples: Int)]

    init(_ records: [WakeRecord]) {
        let now = Date()
        let dayAgo = now.addingTimeInterval(-86_400)
        let weekAgo = now.addingTimeInterval(-7 * 86_400)
        last24h = records.count { $0.startedAt >= dayAgo }
        last7d = records.count { $0.startedAt >= weekAgo }
        let background = records
            .filter { $0.trigger.isBackground }
            .sorted { $0.startedAt < $1.startedAt }
        background24h = background.count { $0.startedAt >= dayAgo }
        cutShort = records.count { $0.outcome == .expired || $0.outcome == .interrupted }
        totalSamples = records.reduce(0) { $0 + $1.samples }
        lastBackgroundWake = background.last?.startedAt
        let gaps = zip(background.dropFirst(), background)
            .map { later, earlier in later.startedAt.timeIntervalSince(earlier.startedAt) }
            .sorted()
        if gaps.isEmpty {
            medianBackgroundGap = nil
        } else if gaps.count.isMultiple(of: 2) {
            let upper = gaps.count / 2
            medianBackgroundGap = (gaps[upper - 1] + gaps[upper]) / 2
        } else {
            medianBackgroundGap = gaps[gaps.count / 2]
        }
        byTrigger = WakeTrigger.allCases.compactMap { trigger in
            let matching = records.filter { $0.trigger == trigger }
            guard !matching.isEmpty else { return nil }
            return (trigger, matching.count, matching.reduce(0) { $0 + $1.samples })
        }
    }
}

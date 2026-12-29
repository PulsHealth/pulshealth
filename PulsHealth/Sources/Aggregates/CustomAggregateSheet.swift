import SwiftUI
import PulsHealthSync

/// Add Aggregate → Custom…, in Sync, Export or Request data: pick a value, an interval and
/// the devices, see what it would have produced recently and how many values
/// it makes, then Add. Nothing is added until Add.
struct CustomAggregateSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let descriptor: HealthTypeDescriptor
    let scope: AggregateScope
    @State private var function: AggregateFunction
    @State private var unit: AggregateIntervalUnit
    @State private var deviceFilter: AggregateDeviceFilter = .all
    @State private var readout: String?

    init(descriptor: HealthTypeDescriptor, scope: AggregateScope) {
        self.descriptor = descriptor
        self.scope = scope
        let start = AggregateConfig.dailyDefault(for: descriptor.identifier)
        _function = State(initialValue: start?.function ?? .average)
        _unit = State(initialValue: .day)
    }

    private var config: AggregateConfig {
        AggregateConfig(
            typeIdentifier: descriptor.identifier, function: function,
            intervalValue: 1, intervalUnit: unit, deviceFilter: deviceFilter)
    }

    private var isDuplicate: Bool {
        model.aggregateList(scope).duplicates(config)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        TypeIcon(descriptor)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(descriptor.localizedName)
                            Text(config.unitString ?? "")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Value") {
                    Picker("Value", selection: $function) {
                        ForEach(AggregateFunction.choices(for: descriptor.identifier)) {
                            Text($0.plainName).tag($0)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                Section("Every") {
                    Picker("Every", selection: $unit) {
                        ForEach(AggregateIntervalUnit.choices) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Picker("Devices", selection: $deviceFilter) {
                        ForEach(AggregateDeviceFilter.allCases) { Text($0.choiceName).tag($0) }
                    }
                }
                Section {
                    AggregatePreviewPane(
                        config: config, days: previewDays, color: descriptor.group.color, readout: $readout)
                    if let readout {
                        Text(readout)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                } header: {
                    Text(previewTitle)
                } footer: {
                    Text(isDuplicate ? duplicateText : countText)
                }
            }
            .navigationTitle("Custom Aggregate")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        model.editAggregates(scope) { $0.add(config) }
                        dismiss()
                    }
                    .disabled(isDuplicate)
                }
            }
            .onAppear {
                // Opens on the daily default, or on the first interval the
                // type does not have yet, so it does not open on something it
                // cannot add.
                let list = model.aggregateList(scope)
                if let free = [AggregateIntervalUnit.day, .hour, .week, .month].first(where: { unit in
                    !list.duplicates(config.with(interval: (1, unit)))
                }) {
                    unit = free
                }
            }
            // Asks iOS once for a type it has never asked about, as a type's
            // page in Explore does; without access the preview reads empty.
            .task { await model.explore.requestAccessIfNeeded(descriptor.identifier) }
        }
    }

    /// Enough of the past to show a few values at any interval.
    private var previewDays: Int {
        switch unit {
        case .minute, .hour: 7
        case .day: 30
        case .week: 182
        case .month: 365
        }
    }

    private var previewTitle: String {
        switch unit {
        case .minute, .hour: String(localized: "Preview · Last 7 Days", comment: "Above a chart")
        case .day: String(localized: "Preview · Last 30 Days", comment: "Above a chart")
        case .week: String(localized: "Preview · Last 6 Months", comment: "Above a chart")
        case .month: String(localized: "Preview · Last 12 months", comment: "Above a chart")
        }
    }

    private var duplicateText: String {
        String(
            localized: "\(descriptor.localizedName) already has \(config.label.withArticle).",
            comment: "A type of health data, such as Steps, then an aggregate’s name as it is on its row, such as Daily total (in English: a daily total); put it in quotation marks if grammar asks.")
    }

    /// How many values it makes: in Sync from its start date to now, in an
    /// export over the export's range.
    private var countText: String {
        let now = Date()
        switch scope {
        case .sync:
            let start = model.config.startDate
            let count = config.approximateValueCount(from: start, to: now)
            return String(
                localized: "About \(approximateCount(count)) values since \(start.shown(date: .abbreviated, time: .omitted)).",
                comment: "How many values an aggregate makes, about. The second placeholder is a date.")
        case .export:
            let dates = model.export.draft.dates(now: now)
            let start = dates.start
                ?? model.explore.quickFacts[descriptor.identifier]?.earliestStart
                ?? model.config.startDate
            let count = config.approximateValueCount(from: start, to: dates.end ?? now)
            return String(localized: "About \(approximateCount(count)) values in this export.", comment: "How many values an aggregate makes, about")
        case .request:
            let draft = model.sharing.requestDraft
            guard draft.isOnce else {
                let month = Calendar.current.date(byAdding: .day, value: 30, to: now) ?? now
                let count = config.approximateValueCount(from: now, to: month)
                return String(localized: "About \(approximateCount(count)) values every 30 days.", comment: "How many values an aggregate makes, about").withLocalDigits
            }
            let count = config.approximateValueCount(from: draft.days.lowerBound, to: draft.days.upperBound)
            return String(localized: "About \(approximateCount(count)) values in this copy.", comment: "How many values an aggregate makes, about")
        }
    }
}

/// The values an aggregate would have produced over the last `days`,
/// computed as the sync computes them (`HealthExplorer.aggregatePreview`) and
/// sent nowhere, with its empty, error and loading states. Recomputed after
/// a short pause whenever the aggregate or the window changes, and quietly
/// when Health may answer differently: back from Settings with other access,
/// a new reading, or a finished analysis.
struct AggregatePreviewPane: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    let config: AggregateConfig
    let days: Int
    let color: Color
    @Binding var readout: String?
    /// The unit the host shows values in; the aggregate's own when nil.
    var display: DisplayUnit?
    /// False when the host already shows the unit beside the title.
    var showsUnit = true
    @State private var buckets: [HealthExplorer.AggregateBucket] = []
    /// Of the buckets on screen, which are the last window's until the new are in.
    @State private var windowStart: Date?
    /// The aggregate and window the buckets on screen are for.
    @State private var computed: Request.Subject?
    @State private var isComputing = true
    @State private var error: String?

    var body: some View {
        Group {
            if let error {
                PreviewState(
                    title: String(localized: "Could not compute", comment: "In place of a chart, above the reason"),
                    symbol: "exclamationmark.triangle", message: error, tint: .orange)
            } else if !isComputing, !buckets.contains(where: { $0.value != nil }) {
                // Buckets without a value are no data either: say so rather
                // than draw a grid with nothing on it.
                PreviewState(
                    title: String(localized: "No values", comment: "In place of a chart"), symbol: "chart.bar",
                    message: String(localized: "Nothing in this window.", comment: "In place of a chart. This window: the time the chart covers"))
            } else if !buckets.contains(where: { $0.value != nil }) {
                ProgressView().frame(maxWidth: .infinity, minHeight: 200)
            } else {
                // The spinner sits top-leading: the chart's top-trailing
                // corner is where its unit label is.
                AggregatePreviewChart(
                    buckets: buckets, function: config.function,
                    unit: shownUnit.label,
                    showsUnit: showsUnit,
                    windowStart: windowStart,
                    color: color, readout: $readout)
                .opacity(isComputing ? 0.6 : 1)
                .overlay(alignment: .topLeading) {
                    if isComputing { ProgressView().controlSize(.small).padding(6) }
                }
            }
        }
        .task(id: request) { await compute(request) }
    }

    private struct Request: Equatable {
        struct Subject: Equatable {
            let series: String
            let days: Int
        }
        let subject: Subject
        let isActive: Bool
        let readableSince: Date?
        let latest: Date?
        let analyzed: Date?
    }

    private var request: Request {
        let facts = model.explore.quickFacts[config.typeIdentifier]
        return Request(
            subject: .init(series: config.seriesIdentity, days: days), isActive: scenePhase == .active,
            readableSince: facts?.readableSince, latest: facts?.latestStart,
            analyzed: model.explore.profiles[config.typeIdentifier]?.computedAt)
    }

    private func compute(_ request: Request) async {
        guard request.isActive else { return }
        if computed != request.subject {
            readout = nil
            isComputing = true
            error = nil
        }
        // Debounce: a control tapped twice computes once. A newer change
        // cancels this task (`.task(id:)`) before it gets further.
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        let to = Date()
        let from = Calendar.current.date(byAdding: .day, value: -days, to: to) ?? to
        #if DEBUG
        if ExploreFixtures.isEnabled {
            buckets = shown(ExploreFixtures.buckets(for: config, days: days))
            windowStart = from
            computed = request.subject
            isComputing = false
            return
        }
        #endif
        let anchor = Calendar.current.startOfDay(for: model.appliedConfig.startDate)
        do {
            let result = try await model.explore.explorer.aggregatePreview(
                config, from: from, to: to, gridAnchor: anchor)
            guard !Task.isCancelled else { return }
            buckets = shown(result)
            windowStart = from
            computed = request.subject
            error = nil
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            self.error = ExploreModel.friendlyMessage(for: error)
            buckets = []
        }
        isComputing = false
    }

    private var shownUnit: DisplayUnit {
        display ?? DisplayUnit(canonical: config.unitString, label: config.unitString)
    }

    /// The buckets in the unit the chart names.
    private func shown(_ buckets: [HealthExplorer.AggregateBucket]) -> [HealthExplorer.AggregateBucket] {
        buckets.map { bucket in
            var bucket = bucket
            bucket.value = bucket.value.map(shownUnit.value)
            return bucket
        }
    }

    /// The chart slot's empty and error states, the chart's own height so the
    /// card does not jump between them, with explicit fonts: `EmptyState`
    /// (`ContentUnavailableView`) is sized for a whole screen and its title
    /// grows with the runtime (larger on iOS 27), so inside a card it read
    /// bigger than every other state text around it.
    private struct PreviewState: View {
        let title: String
        let symbol: String
        let message: String
        var tint: Color = .secondary

        var body: some View {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 200)
        }
    }
}

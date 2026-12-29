import PulsHealthSync
import SwiftUI

/// The per-type screen the Explore tab opens: what HealthKit holds for one
/// catalog type. One sentence says what it is (`TypeDescriptions`), its
/// values over time follow, then the scan's facts
/// (`TypeProfile`), its range, and how it is recorded, with one-time export
/// selection in the toolbar and in the chart's own menu.
///
/// Everything numeric comes from `ExploreModel`; nothing here reads
/// HealthKit itself except the values chart, which goes through the
/// explorer (read-only, no sync state).
struct TypePageView: View {
    let identifier: String
    @Environment(AppModel.self) private var model
    @Environment(TypeActions.self) private var typeActions
    @State private var showsExportChoices = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase

    private var descriptor: HealthTypeDescriptor? { HealthTypeCatalog.descriptor(for: identifier) }
    private var knowledge: TypeKnowledge? { TypeKnowledge.article(for: identifier) }

    var body: some View {
        if let descriptor {
            content(descriptor)
        } else {
            EmptyState(title: String(localized: "Unknown type"), symbol: "questionmark.circle", message: identifier)
        }
    }

    private func content(_ descriptor: HealthTypeDescriptor) -> some View {
        let explore = model.explore
        let profile = explore.profiles[identifier]
        let facts = explore.quickFacts[identifier]
        let color = descriptor.group.color
        return List {
            if let description = TypeDescriptions.text(for: identifier) {
                descriptionSection(description)
            }
            if showsValues(profile: profile, facts: facts) {
                liveSections(descriptor, color: color)
            } else if descriptor.kind == .workout, facts?.latestStart != nil {
                // None in the past year, which is all the cards above cover.
                Section { NavigationLink("Show All Workouts") { AllWorkoutsView() } }
            }
            if showsValues(profile: profile, facts: facts), descriptor.kind == .quantity,
               !BloodPressureSection.covers(identifier),
               !HealthTypeCatalog.allowedAggregateFunctions(for: identifier).isEmpty {
                ValuesOverTimeSection(descriptor: descriptor)
            }
            if descriptor.kind == .activitySummary, showsValues(profile: profile, facts: facts) {
                // A value and a goal a day: there is nothing left to analyze.
                ActivityRingsSections()
            } else {
                if let progress = explore.running[identifier] {
                    progressSection(descriptor, progress: progress)
                }
                if let profile {
                    if profile.sampleCount > 0 {
                        summaryCard(descriptor, profile: profile, facts: facts)
                    } else if explore.running[identifier] == nil {
                        emptyCard(descriptor, profile: profile, facts: facts)
                    }
                } else if explore.running[identifier] == nil {
                    analyzeCard(descriptor, facts: facts)
                }
                if descriptor.kind == .category {
                    // Static reference from the knowledge base, so it is worth
                    // showing before (or without) an analysis; the counts join
                    // it once there is a profile.
                    CategoryValuesSection(
                        profile: (profile?.sampleCount ?? 0) > 0 ? profile : nil, knowledge: knowledge, color: color,
                        // Two devices' records of one night would be added up;
                        // the chart above counts it once.
                        showsTime: identifier != "HKCategoryTypeIdentifierSleepAnalysis")
                }
                if let profile {
                    distributionSection(descriptor, profile: profile, color: color)
                    if !profile.dailyCounts.isEmpty, !drawsItsReadings(descriptor) {
                        ReadingCountsSection(profile: profile, color: color)
                    }
                    RecordingSection(profile: profile, color: color)
                }
            }
        }
        .navigationTitle(descriptor.pageTitle)
        .navigationBarTitleDisplayMode(.large)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { actions(descriptor) } }
        .sheet(isPresented: $showsExportChoices) {
            TypeDataSelectionSheet(descriptor: descriptor,
                configuration: SyncConfiguration(enabledTypes: model.export.draft.types, aggregates: model.export.draft.aggregates),
                scope: .export)
        }
        .task(id: scenePhase) {
            // Browsing never starts analysis or presents Health permissions.
            // Analyze requests access when needed; existing profiles stay put
            // until the user chooses Refresh or Rescan. Read again on the way
            // back from Settings, where Health access may have changed.
            guard scenePhase == .active else { return }
            await explore.refreshQuickFacts(for: [identifier])
        }
    }

    /// The chart needs data it may read: an analysis that found some, or a reading
    /// from the past year, which only a type with Health access reports.
    /// Before that it could draw nothing but an error.
    private func showsValues(profile: TypeProfile?, facts: TypeQuickFacts?) -> Bool {
        if (profile?.sampleCount ?? 0) > 0 { return true }
        guard let latest = facts?.latestStart else { return false }
        return latest > Date().addingTimeInterval(-365 * 86_400)
    }

    /// Whether the page draws the readings themselves, which says more than how
    /// many there were each day.
    private func drawsItsReadings(_ descriptor: HealthTypeDescriptor) -> Bool {
        identifier == "HKCategoryTypeIdentifierSleepAnalysis"
            || [.workout, .stateOfMind, .ecg].contains(descriptor.kind)
    }

    /// The cards of a type that a chart of values or counts does not suit.
    @ViewBuilder
    private func liveSections(_ descriptor: HealthTypeDescriptor, color: Color) -> some View {
        if identifier == "HKCategoryTypeIdentifierSleepAnalysis" {
            LiveReadings(title: String(localized: "Each night", comment: "Title of a chart of sleep"), fixture: { DebugReadings.nights }) {
                try await $0.sleepNights(from: $1)
            } content: { SleepNightsSection(nights: $0) }
        } else if descriptor.kind == .workout {
            LiveReadings(title: String(localized: "Time per week", comment: "Title of a chart of workouts"), fixture: { DebugReadings.workoutReadings }) {
                try await $0.workoutReadings(from: $1)
            } content: { WorkoutsSections(workouts: $0, color: color) }
        } else if descriptor.kind == .stateOfMind {
            LiveReadings(title: String(localized: "How pleasant each entry was", comment: "Title of a chart of moods the person logged"), fixture: { DebugReadings.moods }) {
                try await $0.moodReadings(from: $1)
            } content: { MoodSections(moods: $0, color: color) }
        } else if descriptor.kind == .ecg {
            LiveReadings(title: String(localized: "Recent recordings", comment: "Title of a list of ECGs"), fixture: { DebugReadings.ecgs }) {
                try await $0.ecgReadings(from: $1)
            } content: { ECGSection(recordings: $0) }
        } else if BloodPressureSection.covers(identifier) {
            LiveReadings(title: String(localized: "Blood pressure"), fixture: { DebugReadings.bloodPressure }) {
                try await $0.bloodPressureReadings(from: $1)
            } content: { BloodPressureSection(readings: $0, color: color) }
        }
    }

    /// Plain text under the title, in line with it, rather than a card.
    private func descriptionSection(_ text: String) -> some View {
        Section {
        } header: {
            // A header, not a row: a row's rounded corners cut into text that
            // starts at its edge.
            Text(text)
                .font(.body)
                // The colour, not `.secondary`: a header is secondary already,
                // and twice over it is too faint to read.
                .foregroundStyle(Color(uiColor: .secondaryLabel))
                .textCase(nil)
                .fixedSize(horizontal: false, vertical: true)
                .listRowInsets(EdgeInsets())
                .accessibilityRemoveTraits(.isHeader)
        }
        .listSectionSpacing(.compact)
    }

    // MARK: - Summary

    /// The scan in four numbers, then whatever limits them: an early stop, a
    /// Health access date, an error. Nothing is said when nothing does.
    private func summaryCard(
        _ descriptor: HealthTypeDescriptor, profile: TypeProfile, facts: TypeQuickFacts?
    ) -> some View {
        let first = facts?.earliestStart ?? profile.earliestStart
        let last = facts?.latestStart ?? profile.latestStart
        return Section {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: gridColumns, spacing: 16) {
                    StatTile(label: String(localized: "Latest", comment: "Label over how long ago the newest reading was"), value: last?.relativeString ?? String(localized: "None", comment: "In place of a date or a value there is none of"))
                    StatTile(label: String(localized: "Since", comment: "Label over the month of the first reading"), value: first?.shown(.dateTime.month(.abbreviated).year()) ?? String(localized: "None", comment: "In place of a date or a value there is none of"))
                    StatTile(label: String(localized: "Readings", comment: "Label over a number"), value: profile.sampleCount.compactString)
                    StatTile(
                        label: String(localized: "Days with data", comment: "Label over a number"),
                        value: (profile.coverage?.daysWithSamples ?? profile.dailyCounts.count).compactString)
                }
                summaryNotes(descriptor, profile: profile)
                Divider()
                HStack(spacing: 12) {
                    if model.explore.isStale(identifier) {
                        StatusDot(
                            text: model.explore.readableHistoryChanged(identifier)
                                ? String(localized: "Health access changed") : String(localized: "New data in Health"),
                            color: .orange)
                    } else {
                        Text(profileScope(profile))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    // An HStack, not a Label: a list row spaces a Label's
                    // icon as if it led the row.
                    Button { model.explore.analyze(identifier, force: true) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.clockwise").accessibilityHidden(true)
                            Text("Update").fixedSize()
                        }
                        .font(.subheadline.weight(.medium))
                    }
                    .buttonStyle(.borderless)
                    .disabled(model.explore.running[identifier] != nil)
                }
            }
            .padding(.vertical, 6)
        }
    }

    @ViewBuilder
    private func summaryNotes(_ descriptor: HealthTypeDescriptor, profile: TypeProfile) -> some View {
        if let error = model.explore.errors[identifier] {
            note(error, color: .orange)
        }
        if !profile.isComplete {
            note(
                String(localized: "The scan stopped early, so these numbers are too low.") + " " + (profile.failureReason ?? ""),
                color: .orange)
        } else if let reason = profile.failureReason {
            note(reason)
        }
        if let since = profile.readableSince {
            // iOS 27 limited history access: the scan started here, not at
            // the lookback, and every number covers only this part.
            HealthAccessNote(since: since, typeName: descriptor.localizedName)
        }
        if profile.unmappableCount > 0 {
            if let unit = descriptor.plainUnit ?? profile.unitString {
                note(String(localized: "\(profile.unmappableCount) readings are not in \(unit)", comment: "A number, then a unit such as kg"))
            } else {
                note(String(localized: "\(profile.unmappableCount) readings are not in this unit"))
            }
        }
    }

    private func note(_ text: String, color: Color = .secondary) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func progressSection(_ descriptor: HealthTypeDescriptor, progress: ProfileProgress) -> some View {
        Section {
            ProgressBanner(
                title: String(localized: "Analyzing \(descriptor.localizedName)", comment: "Progress; the name of a type of health data"),
                subtitle: progressText(progress),
                fraction: model.explore.fraction(for: identifier),
                onCancel: { model.explore.cancel(identifier) })
        }
    }

    /// Before the first analysis, or after one that failed: what is
    /// already known about the type, and the button that finds out the rest.
    @ViewBuilder
    private func analyzeCard(_ descriptor: HealthTypeDescriptor, facts: TypeQuickFacts?) -> some View {
        let error = model.explore.errors[identifier]
        if let first = facts?.earliestStart, let last = facts?.latestStart {
            Section {
                VStack(alignment: .leading, spacing: 16) {
                    factTiles(first: first, last: last)
                    if let error { note(error, color: .orange) }
                    analyzeButton()
                }
                .padding(.vertical, 6)
            }
        } else if let error {
            // Missing quick facts can mean permission has not been requested,
            // so only an analysis that failed reports an empty result.
            CardSection(
                facts == nil ? String(localized: "Not analyzed") : String(localized: "No data"),
                subtitle: facts == nil ? nil
                    : String(localized: "Apple Health holds no \(descriptor.localizedName) data, or read access was declined. iOS does not tell apps which.", comment: "The name of a type of health data")
            ) {
                note(error, color: .orange)
                analyzeButton()
            }
        } else {
            Section {
                analyzeButton()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
        }
    }

    /// After an analysis that found nothing: either the past year is empty,
    /// or HealthKit shows no reading at all.
    private func emptyCard(
        _ descriptor: HealthTypeDescriptor, profile: TypeProfile, facts: TypeQuickFacts?
    ) -> some View {
        CardSection(facts?.latestStart == nil ? String(localized: "No data") : String(localized: "Nothing in the past year")) {
            if facts?.latestStart == nil {
                DetailsButton(label: String(localized: "Why there is no data")) {
                    Text("Apple Health has no \(descriptor.localizedName) data, or PulsHealth may not read it. iOS does not tell apps which.")
                    Text("To check, open Settings → Privacy & Security → Health → PulsHealth.")
                }
            }
        } content: {
            // The spacing of the card this stands in for.
            VStack(alignment: .leading, spacing: 16) {
                if let first = facts?.earliestStart, let last = facts?.latestStart {
                    factTiles(first: first, last: last)
                }
                summaryNotes(descriptor, profile: profile)
                analyzeButton(String(localized: "Check Again", comment: "Button"))
            }
            .padding(.top, 6)
        }
    }

    private func factTiles(first: Date, last: Date) -> some View {
        LazyVGrid(columns: gridColumns, spacing: 16) {
            StatTile(label: String(localized: "Latest", comment: "Label over how long ago the newest reading was"), value: last.relativeString)
            StatTile(label: String(localized: "Since", comment: "Label over the month of the first reading"), value: first.shown(.dateTime.month(.abbreviated).year()))
        }
    }

    private func analyzeButton(_ title: String = String(localized: "Analyze", comment: "Button")) -> some View {
        Button { model.explore.analyze(identifier, force: true) } label: {
            Text(title).fontWeight(.semibold).frame(maxWidth: .infinity)
        }
        .filledButtonStyle()
        .controlSize(.large)
    }

    private func progressText(_ progress: ProfileProgress) -> String {
        switch progress.phase {
        case .probing: return String(localized: "Starting", comment: "Progress of an analysis")
        case .scanning:
            var text = String(localized: "\(progress.samplesScanned) samples scanned")
            if let through = progress.scannedThrough {
                text += " · " + String(
                    localized: "through \(through.shown(date: .abbreviated, time: .omitted))",
                    comment: "After “1,200 samples scanned · ”: the date the scan has reached")
            }
            return text
        case .finishing: return String(localized: "Finishing · \(progress.samplesScanned) samples", comment: "Progress of an analysis")
        }
    }

    private var gridColumns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 1
            : (dynamicTypeSize >= .xxxLarge || sizeClass == .compact ? 2 : 4)
        return Array(repeating: GridItem(.flexible(), alignment: .top), count: count)
    }

    // MARK: - Distribution

    @ViewBuilder
    private func distributionSection(_ descriptor: HealthTypeDescriptor, profile: TypeProfile, color: Color) -> some View {
        switch descriptor.kind {
        case .quantity:
            if let values = profile.values, values.count > 0 {
                ValueRangeSection(
                    values: values, display: descriptor.displayUnit(), color: color)
            }
        case .category:
            EmptyView()  // the values card sits above
        case .workout:
            if !profile.labelCounts.isEmpty {
                let rows = profile.labelCounts.sorted { $0.count > $1.count }.map { activity in
                    ShareBars.Row(
                        label: TypeKnowledge.valueName(activity.label), measure: Double(activity.count),
                        measureText: "\(activity.count.shown()) · "
                            + durationString(activity.totalDurationSeconds ?? 0))
                }
                let total = profile.workouts?.totalDurationSeconds
                CardSection(
                    String(localized: "Workouts by activity"),
                    subtitle: total.map { String(localized: "\(durationString($0)) in total", comment: "A duration, such as “7h 20m”") }
                ) {
                    ShareBars(rows: rows, color: color)
                }
            }
        default:
            if !profile.labelCounts.isEmpty {
                let rows = profile.labelCounts.sorted { $0.count > $1.count }.map { label in
                    ShareBars.Row(
                        label: descriptor.kind == .ecg
                            ? ECGSection.result(label.label) : TypeKnowledge.valueName(label.label),
                        measure: Double(label.count),
                        measureText: label.count.shown())
                }
                CardSection(String(localized: "Values", comment: "Title over the values a type records, such as Asleep and In bed")) {
                    ShareBars(rows: rows, color: color)
                }
            }
        }
    }

    // MARK: - Actions

    private func actions(_ descriptor: HealthTypeDescriptor) -> some View {
        Menu {
            if model.export.isRunning {
                Button("View Export in Progress", systemImage: "square.and.arrow.up") { typeActions.open(.export) }
            } else {
                let selected = model.export.draft.types.contains(identifier)
                    || model.export.draft.aggregates.contains { $0.typeIdentifier == identifier }
                Button(selected ? "Edit Export Selection" : "Add to Export", systemImage: "square.and.arrow.up") {
                    showsExportChoices = true
                }
                if selected {
                    Button("Open Export", systemImage: "arrow.forward") {
                        model.export.prepareDraft()
                        typeActions.open(.export)
                    }
                }
            }
        } label: {
            Label("Export", systemImage: "square.and.arrow.up")
        }
        .accessibilityIdentifier("typeActions.menu")
    }
}

// MARK: - Helpers

/// The part of the history a profile covers, as the page says it.
private func profileScope(_ profile: TypeProfile) -> String {
    guard let days = profile.lookbackDays else { return String(localized: "All history", comment: "An analysis covers every reading there is") }
    return days == 365
        ? String(localized: "Last 12 months", comment: "The time an analysis covers")
        : String(localized: "Past \(days) days", comment: "The time an analysis covers")
}

/// A gap between samples: seconds for the short ones, days for the long.
func gapString(_ seconds: TimeInterval) -> String {
    if seconds >= 2 * 86_400 { return String(localized: "\((seconds / 86_400).fixed()) d", comment: "Days, short") }
    if seconds >= 5_400 { return ShortTime.hours((seconds / 3_600).shown(.number.precision(.fractionLength(0...1)))) }
    if seconds >= 90 { return ShortTime.minutes((seconds / 60).fixed()) }
    // Decided on the rounded milliseconds: a Watch's 0.9999 s gap is "1 s",
    // not "1000 ms".
    if (seconds * 1_000).rounded() >= 1_000 { return ShortTime.seconds(seconds.fixed()) }
    return ShortTime.milliseconds((seconds * 1_000).fixed())
}

/// iOS 27's limited history: the date the readable part starts, and behind the
/// ⓘ how to share the rest.
private struct HealthAccessNote: View {
    let since: Date
    let typeName: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Health access starts \(since.shown(date: .abbreviated, time: .omitted))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            DetailsButton(label: String(localized: "About limited Health access")) {
                Text("iOS lets PulsHealth read only recent \(typeName) data.")
                Text("To include the rest, choose Full Access in Settings → Privacy & Security → Health → PulsHealth.")
            }
        }
    }
}

// MARK: - Sections

/// Three numbers a person can read, and the shape of the data under them.
private struct ValueRangeSection: View {
    let values: TypeProfile.ValueDistribution
    let display: DisplayUnit
    let color: Color
    @State private var readout: String?

    private var histogram: TypeProfile.Histogram {
        var histogram = values.histogram
        histogram.lowerBound = display.value(histogram.lowerBound)
        histogram.upperBound = display.value(histogram.upperBound)
        return histogram
    }

    /// The share of readings the chart leaves off its axis: the tails that
    /// would otherwise squash every bar into a corner.
    private var outside: Double {
        Double(values.histogram.belowCount + values.histogram.aboveCount) / Double(max(values.count, 1))
    }

    var body: some View {
        CardSection(readout ?? String(localized: LocalizedStringResource("card.range", defaultValue: "Range", comment: "Title over the lowest, median and highest value"))) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 8) { tiles }
                VStack(alignment: .leading, spacing: 12) { tiles }
            }
            .padding(.vertical, 4)
            HistogramChart(histogram: histogram, unit: display.label, color: color, readout: $readout)
            if outside >= 0.05 {
                Text("\(outside.shown(.percent.precision(.fractionLength(0)))) of readings fall outside this chart")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var tiles: some View {
        StatTile(label: String(localized: "Lowest", comment: "Label over the lowest value"), value: formatValue(display.value(values.min)), unit: display.label)
        StatTile(label: String(localized: "Median", comment: "Label over the median value"), value: formatValue(display.value(values.median)), unit: display.label)
        StatTile(label: String(localized: "Highest", comment: "Label over the highest value"), value: formatValue(display.value(values.max)), unit: display.label)
    }
}

private struct ReadingCountsSection: View {
    let profile: TypeProfile
    let color: Color
    @State private var window: TimeWindow = .month
    @State private var readout: String?

    var body: some View {
        // The year's bars are a week each.
        CardSection(readout ?? (window == .year ? String(localized: "Readings per week") : String(localized: "Readings per day"))) {
            Picker("Window", selection: $window) {
                ForEach(TimeWindow.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            DailyCountsChart(dailyCounts: profile.dailyCounts, window: window, color: color, readout: $readout)
        }
    }
}

/// Every value HealthKit defines for a category type — from the knowledge
/// base, in enum order — and how much of the data each holds. What a value
/// means is one tap away, behind the ⓘ. A value with no samples stays in the list as an empty bar,
/// so the page says what the type *can* record, not only what it did.
/// Values seen in the data that the article does not know are appended
/// by raw value.
private struct CategoryValuesSection: View {
    let profile: TypeProfile?
    let knowledge: TypeKnowledge?
    let color: Color
    var showsTime = true
    @State private var measure: Measure = .count

    enum Measure: CaseIterable, Identifiable {
        case count, time

        var id: Self { self }
        var title: String {
            switch self {
            case .count: String(localized: "Readings", comment: "A segment to pick: how many readings each value has")
            case .time: String(localized: "Time", comment: "A segment to pick: how long each value lasted")
            }
        }
    }

    private struct Entry: Identifiable {
        let id: String
        let name: String
        let description: String?
        let count: Int
        let duration: TimeInterval
    }

    private var entries: [Entry] {
        let counts = profile?.labelCounts ?? []
        var seen = Set<Int>()
        var result: [Entry] = []
        for value in knowledge?.categoryValues ?? [] {
            let match = value.value.flatMap { raw in counts.first { $0.rawValue == raw } }
            if let raw = value.value { seen.insert(raw) }
            result.append(
                Entry(
                    id: value.value.map { "kb-\($0)" } ?? "kb-\(value.name ?? UUID().uuidString)",
                    name: value.displayName, description: value.localizedDescription,
                    count: match?.count ?? 0, duration: match?.totalDurationSeconds ?? 0))
        }
        for label in counts where label.rawValue.map({ !seen.contains($0) }) ?? true {
            result.append(
                Entry(
                    id: "data-\(label.label)",
                    name: label.rawValue.map(TypeKnowledge.unnamed) ?? TypeKnowledge.valueName(label.label),
                    description: nil,
                    count: label.count, duration: label.totalDurationSeconds ?? 0))
        }
        return result
    }

    /// Time is only worth a toggle when the samples have length: sleep
    /// stages and stand hours do, a logged symptom is an instant.
    private var totalDuration: TimeInterval { entries.reduce(0) { $0 + $1.duration } }
    private var hasDuration: Bool { showsTime && totalDuration >= 60 }

    private var rows: [ShareBars.Row] {
        entries.map { entry in
            let text: String
            if profile == nil {
                text = ""
            } else {
                switch measure {
                case .count: text = entry.count.shown()
                case .time: text = entry.count == 0 ? "0" : durationString(entry.duration)
                }
            }
            return ShareBars.Row(
                id: entry.id, label: entry.name,
                measure: measure == .count ? Double(entry.count) : entry.duration, measureText: text)
        }
    }

    var body: some View {
        // One value ("Not applicable", for a notification) says nothing.
        if entries.count > 1 {
            CardSection(String(localized: "Values", comment: "Title over the values a type records, such as Asleep and In bed")) {
                if hasDuration || entries.contains(where: { $0.description != nil }) { details }
            } content: {
                if hasDuration {
                    Picker("Measure", selection: $measure) {
                        ForEach(Measure.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                if profile == nil {
                    // Names only: an empty bar would read as a zero.
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(entries) { Text($0.name).font(.subheadline) }
                    }
                } else {
                    ShareBars(rows: rows, color: color)
                        .padding(.top, 4)
                }
            }
            .onAppear { if hasDuration { measure = .time } }
        }
    }

    private var details: some View {
        DetailsButton(label: String(localized: "About these values")) {
            ForEach(entries) { entry in
                if let description = entry.description {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.name).fontWeight(.semibold)
                        Text(description).foregroundStyle(.secondary)
                    }
                }
            }
            if hasDuration {
                Text("Time recorded by two devices at once is counted twice.").foregroundStyle(.secondary)
            }
        }
    }
}

/// How often, how many, and from what, in one card without notes.
private struct RecordingSection: View {
    let profile: TypeProfile
    let color: Color
    @State private var showsDevices = false

    private var sources: [(name: String, count: Int)] {
        profile.sources.sorted { $0.count > $1.count }.map { ($0.name, $0.count) }
    }
    private var devices: [(name: String, count: Int)] {
        profile.devices.sorted { $0.count > $1.count }.map { ($0.name ?? $0.model ?? String(localized: "No device", comment: "Readings without a device name"), $0.count) }
    }
    /// The switch is only worth showing when the two lists say different things.
    private var offersDevices: Bool {
        !sources.isEmpty && !devices.isEmpty && sources.map(\.name) != devices.map(\.name)
    }

    var body: some View {
        let rows = showsDevices || sources.isEmpty ? devices : sources
        if profile.cadence != nil || !rows.isEmpty {
            CardSection(String(localized: "How it’s recorded")) {
                if let cadence = profile.cadence {
                    let days = max(profile.coverage?.daysWithSamples ?? profile.dailyCounts.count, 1)
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 8) { tiles(cadence, days: days) }
                        VStack(alignment: .leading, spacing: 12) { tiles(cadence, days: days) }
                    }
                    .padding(.vertical, 4)
                }
                if profile.cadence != nil, !rows.isEmpty { Divider() }
                if offersDevices {
                    Picker("Breakdown", selection: $showsDevices) {
                        Text("Source").tag(false)
                        Text("Device").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                let total = rows.reduce(0) { $0 + $1.count }
                ShareBars(
                    rows: rows.enumerated().map { index, row in
                        ShareBars.Row(
                            id: "\(index)", label: row.name, measure: Double(row.count),
                            measureText: share(row.count, of: total))
                    }, color: color, whole: Double(total))
            }
        }
    }

    @ViewBuilder private func tiles(_ cadence: TypeProfile.Cadence, days: Int) -> some View {
        StatTile(label: String(localized: "Usually every", comment: "Label over the usual time between two readings, such as “5 min” or “2 days”"), value: plainGap(cadence.medianGapSeconds))
        StatTile(
            label: String(localized: "Readings a day", comment: "Label over the average number of readings per day"),
            value: (Double(profile.sampleCount) / Double(days))
                .shown(.number.precision(.significantDigits(1...3))))
        StatTile(label: String(localized: "Longest gap", comment: "Label over the longest time between two readings"), value: plainGap(cadence.maxGapSeconds))
    }

    private func share(_ count: Int, of total: Int) -> String {
        let share = Double(count) / Double(max(total, 1))
        return share > 0 && share < 0.01 ? "<" + 0.01.shown(.percent.precision(.fractionLength(0))) : share.shown(.percent.precision(.fractionLength(0)))
    }

    private func plainGap(_ seconds: TimeInterval) -> String {
        seconds >= 2 * 86_400 ? String(localized: "\(Int((seconds / 86_400).rounded())) days", comment: "Under “Usually every” or “Longest gap”") : gapString(seconds)
    }
}

/// The type's values over time, first on the page: the buckets an aggregate
/// would produce, computed through the explorer as the sync would compute them
/// and sent nowhere (`AggregatePreviewPane`). One menu holds the choices that
/// change what is computed, and adds the one shown to a one-time export.
private struct ValuesOverTimeSection: View {
    @Environment(TypeActions.self) private var typeActions
    let descriptor: HealthTypeDescriptor
    @Environment(AppModel.self) private var model
    @State private var function: AggregateFunction?
    @State private var interval: AggregateIntervalUnit = .day
    @State private var deviceFilter: AggregateDeviceFilter = .all
    @State private var window: PreviewWindow = .month
    @State private var readout: String?

    enum PreviewWindow: CaseIterable, Identifiable {
        case week, month, year

        var id: Self { self }
        var title: String {
            switch self {
            case .week: String(localized: "7 d", comment: "7 days: a segment to pick, very short")
            case .month: String(localized: "30 d", comment: "30 days: a segment to pick, very short")
            case .year: String(localized: "1 y", comment: "1 year: a segment to pick, very short")
            }
        }
        var days: Int {
            switch self {
            case .week: 7
            case .month: 30
            case .year: 365
            }
        }
    }

    private var functions: [AggregateFunction] {
        AggregateFunction.choices(for: descriptor.identifier)
    }

    /// Whether the page should open on the year: the month before has nothing
    /// in it, or a single day, which leaves nothing to compare it with.
    private var opensOnTheYear: Bool {
        let explore = model.explore
        let profile = explore.profiles[descriptor.identifier]
        if let latest = explore.quickFacts[descriptor.identifier]?.latestStart ?? profile?.latestStart,
           latest < windowStart {
            return true
        }
        // An analysis older than the newest reading can't tell about the month.
        guard let profile, !explore.isStale(descriptor.identifier), profile.dailyCounts.count > 1 else { return false }
        return profile.dailyCounts.filter { $0.day >= windowStart }.count < 2
    }

    /// Where the selected window begins, as the preview computes it.
    private var windowStart: Date {
        Calendar.current.date(byAdding: .day, value: -window.days, to: Date()) ?? Date()
    }

    private var config: AggregateConfig? {
        guard let function else { return nil }
        return AggregateConfig(
            typeIdentifier: descriptor.identifier, function: function,
            intervalValue: 1, intervalUnit: interval, deviceFilter: deviceFilter)
    }

    private var title: String {
        guard let function else { return "" }
        if function == .mostRecent {
            switch interval {
            case .hour: return String(localized: "Hourly latest", comment: "Title of a chart of the last value in each hour")
            case .day: return String(localized: "Daily latest", comment: "Title of a chart of the last value in each day")
            case .week: return String(localized: "Weekly latest", comment: "Title of a chart of the last value in each week")
            case .month: return String(localized: "Monthly latest", comment: "Title of a chart of the last value in each month")
            case .minute: break  // Not a choice here.
            }
        }
        // "Daily total". The device is in the menu only.
        return AggregateConfig(
            typeIdentifier: descriptor.identifier, function: function,
            intervalValue: 1, intervalUnit: interval, deviceFilter: .all).label
    }

    var body: some View {
        CardSection(readout ?? title, subtitle: descriptor.displayUnit().label) {
            Menu {
                Picker("Value", selection: $function) {
                    ForEach(functions) { Text($0.plainName).tag(Optional($0)) }
                }
                .pickerStyle(.menu)
                Picker("Interval", selection: $interval) {
                    ForEach(AggregateIntervalUnit.choices) { Text($0.adjective ?? $0.displayName).tag($0) }
                }
                .pickerStyle(.menu)
                Picker("Device", selection: $deviceFilter) {
                    Text("All devices").tag(AggregateDeviceFilter.all)
                    Text("Apple Watch").tag(AggregateDeviceFilter.watch)
                    Text("iPhone").tag(AggregateDeviceFilter.iphone)
                }
                .pickerStyle(.menu)
                if let config {
                    Section {
                        Button("Add to Export", systemImage: "square.and.arrow.up") {
                            model.export.prepareDraft()
                            model.editAggregates(.export) { $0.add(config) }
                            typeActions.addedToExport(
                                descriptor.localizedName, count: model.export.draft.selectedTypeCount)
                        }
                        .disabled(model.aggregateList(.export).duplicates(config) || model.export.isRunning)
                    }
                }
            } label: {
                Image(systemName: "slider.horizontal.3").font(.body.weight(.medium))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Chart options")
        } content: {
            Picker("Window", selection: $window) {
                ForEach(PreviewWindow.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            if let config {
                AggregatePreviewPane(
                    config: config, days: window.days, color: descriptor.group.color, readout: $readout,
                    display: descriptor.displayUnit(), showsUnit: false)
            }
            if let since = model.explore.quickFacts[descriptor.identifier]?.readableSince,
               since > windowStart {
                // The series starts at the first whole bucket the explorer
                // may read; say so rather than let it look like missing data.
                HealthAccessNote(since: since, typeName: descriptor.localizedName)
            }
        }
        .onAppear {
            guard function == nil else { return }
            function = functions.first
            if opensOnTheYear { window = .year }
        }
    }
}

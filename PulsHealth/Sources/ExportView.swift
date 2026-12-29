import SwiftUI
import PulsHealthSync

/// The Export tab: build an export (raw data types, aggregated types, a range,
/// a format, zipped or not), write it straight from Apple Health to files on the
/// phone and hand them to the share sheet. No server is involved, which is the point: this is
/// the app's whole use for someone who does not run one.
///
/// The view is a rendering of `ExportModel` and owns almost nothing: the draft,
/// the run, its result and the staged files' lifetime all live there, so
/// leaving this screen mid-export neither cancels it nor strands its files.
struct ExportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var sharing = false
    @State private var confirmNewExport = false
    @State private var confirmClearSelection = false
    @State private var saving = false
    @State private var requestsData = false

    var body: some View {
        @Bindable var export = model.export
        return List {
            if showsBuilder {
                idleSections
            } else {
                switch model.export.state {
                case .idle: idleSections
                case .running(let progress): runningSections(progress)
                case .finished(let finished): finishedSections(finished)
                }
            }
        }
        // Close enough together that both buttons, with room around them, clear
        // the tab bar.
        .listSectionSpacing(showsBuilder ? .custom(4) : .compact)
        .navigationTitle("Export")
        .keepsLargeTitle()
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            // Only while choosing: a finished export is not edited.
            if showsBuilder, !model.exportSelection.isEmpty {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Save") { saving = true }.disabled(layoutIssue != nil)
                    Button("Clear") { confirmClearSelection = true }
                }
            }
            // Nothing about saved exports until there is one.
            if showsBuilder, !model.export.saved.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Saved Exports", systemImage: "bookmark") { model.export.showsSaved = true }
                }
            }
        }
        .sheet(isPresented: $saving) {
            SaveExportView(
                draft: model.export.draft,
                name: model.export.saved.first { $0.id == model.export.editing }?.name)
        }
        .sheet(isPresented: $export.showsSaved, onDismiss: {
            if let saved = export.takeSavedToRun() { model.startExport(saved) }
        }) { SavedExportsView() }
        .navigationDestination(isPresented: $requestsData) { RequestDataView { requestsData = false } }
        .alert("Clear export selection?", isPresented: $confirmClearSelection) {
            Button("Clear Selection", role: .destructive) { model.export.clearSelection() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Remove all selected data types and aggregates from this export?")
        }
        .alert("Start a new export?", isPresented: $confirmNewExport) {
            Button("New Export", role: .destructive) { model.export.discard() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This one is deleted from your iPhone. Copies you saved or sent are kept.")
        }
        .reviewRequestOpportunity(.export, blocked: sharing || confirmNewExport || confirmClearSelection || saving || export.showsSaved
            || (model.export.showsDraft && !model.exportSelection.isEmpty))
    }

    /// The controls, rather than a running or finished export.
    private var showsBuilder: Bool {
        switch model.export.state {
        case .idle: true
        case .running: false
        case .finished: model.export.showsDraft
        }
    }

    // MARK: - Idle

    @ViewBuilder private var idleSections: some View {
        if case .finished = model.export.state { lastExportSection }
        if let notice = model.export.notice {
            noticeSection(notice)
        }
        dataSection
        rangeSection
        formatSection
        exportButtonSection
    }

    /// The way back to files that wait to be shared, after something was added
    /// for the next export from Explore.
    private var lastExportSection: some View {
        Section {
            Button { model.export.showsDraft = false } label: {
                HStack(spacing: 14) {
                    TypeIcon(symbol: "checkmark", color: .green, size: .small)
                    Text("Last export").foregroundStyle(Color.primary)
                    Spacer()
                    Text("Ready to share").foregroundStyle(Color.secondary)
                }
                .padding(.vertical, 2)
            }
        }
    }

    /// What goes in the file: raw samples, aggregates, workouts. Each row
    /// names what is chosen, so there is no second list under it.
    private var dataSection: some View {
        let draft = model.export.draft
        let types = HealthTypeCatalog.all
            .filter { draft.types.contains($0.identifier) && $0.identifier != HealthTypeCatalog.workoutIdentifier }
            .map(\.localizedName)
        let aggregated = AggregateList(draft.aggregates).typeIdentifiers
        let aggregates = HealthTypeCatalog.all.filter { aggregated.contains($0.identifier) }.map(\.localizedName)
        return Section("Data") {
            NavigationLink { RawSamplesPicker(scope: .export) } label: {
                ChosenDataRow(title: String(localized: "Raw Samples", comment: "Every single reading, as opposed to aggregates"), names: types, symbol: "waveform.path.ecg", color: .red)
            }
            NavigationLink { AggregatesPicker(scope: .export) } label: {
                ChosenDataRow(title: String(localized: "Aggregates", comment: "Totals and averages per hour, day and so on"), names: aggregates, symbol: "chart.bar.fill", color: .orange)
            }
            NavigationLink { ExportWorkoutsView() } label: { ExportWorkoutsRow(draft: draft) }
        }
    }

    private var rangeSection: some View {
        @Bindable var export = model.export
        return Section {
            Picker("Range", selection: rangeChoice) {
                ForEach(RangeChoice.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if export.draft.customRange {
                Picker("Custom", selection: Binding(
                    get: { export.draft.countsDays },
                    set: { export.draft.countsDays = $0; model.checkExportRangeAccess() })
                ) {
                    Text("Last days", comment: "One of two buttons side by side, the other is Dates: a number of days up to today").tag(true)
                    Text("Dates").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityIdentifier("export.custom")
            }
            if export.draft.customRange, export.draft.countsDays {
                DaysRow(days: $export.draft.customDays) { model.checkExportRangeAccess() }
            } else if export.draft.customRange {
                DatePicker(
                    "Start",
                    selection: Binding(
                        get: { export.draft.customStart },
                        set: { export.draft.customStart = $0; model.checkExportRangeAccess() }),
                    in: ...export.draft.lastCustomDay(),
                    displayedComponents: .date)
                DatePicker(
                    "End",
                    selection: lastDayBinding,
                    in: export.draft.customStart...,
                    displayedComponents: .date)
            }
        } header: {
            Text("Range")
        } footer: {
            if !export.draft.customRange, let note = export.draft.range.sizeNote { Text(note) }
        }
    }

    private var formatSection: some View {
        @Bindable var export = model.export
        return ExportFormatSection(
            format: $export.draft.format, options: $export.draft.csvOptions, zipped: $export.draft.zipped)
    }

    private var layoutIssue: String? {
        guard model.export.draft.format == .csv,
              model.export.draft.csvOptions.layout == .dailySummary else { return nil }
        return model.export.draft.csvOptions.validationIssue(for: model.export.draft.selection())
    }

    private var exportButtonSection: some View {
        let selection = model.exportSelection
        return Section {
            // One row for both: a row of its own is taller than a button needs,
            // and the second would end behind the tab bar.
            VStack(spacing: 4) {
                Button {
                    model.startExport()
                } label: {
                    Text("Create Export").frame(maxWidth: .infinity)
                }
                .filledButtonStyle()
                .controlSize(.large)
                .disabled(selection.isEmpty || layoutIssue != nil)
                // The same choices, from someone else's iPhone. Nothing is read
                // here, so what holds an export back does not hold this back.
                Button {
                    model.sharing.requestDraft.fill(from: model.export.draft)
                    requestsData = true
                } label: {
                    Text("Send a Request", comment: "Button under Create Export: ask someone else for this data")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .disabled(selection.isEmpty)
                .accessibilityIdentifier("export.request")
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        } footer: {
            if let layoutIssue { Text(layoutIssue).foregroundStyle(.orange) }
        }
        .listSectionSpacing(20)
    }

    /// The segmented picker's choices: the presets, then Custom.
    private enum RangeChoice: Hashable, CaseIterable, Identifiable {
        case preset(ExportRange)
        case custom

        static let allCases: [RangeChoice] = ExportRange.allCases.map { .preset($0) } + [.custom]

        var id: String {
            switch self {
            case .preset(let range): range.rawValue
            case .custom: "custom"
            }
        }

        /// Short, so five fit on a phone.
        var title: String {
            switch self {
            case .preset(.last7Days): String(localized: "7 days", comment: "Short: one of five buttons side by side")
            case .preset(.last30Days): String(localized: "30 days", comment: "Short: one of five buttons side by side")
            case .preset(.lastYear): String(localized: "Year", comment: "The past year. Short: one of five buttons side by side")
            case .preset(.allTime): String(localized: "All", comment: "All time. Short: one of five buttons side by side")
            case .custom: String(localized: "Custom", comment: "Dates of one's own. Short: one of five buttons side by side")
            }
        }
    }

    private var rangeChoice: Binding<RangeChoice> {
        Binding(
            get: { model.export.draft.customRange ? .custom : .preset(model.export.draft.range) },
            set: { choice in
                switch choice {
                case .preset(let range):
                    model.export.draft.customRange = false
                    model.export.draft.range = range
                case .custom:
                    model.export.draft.customRange = true
                }
                model.checkExportRangeAccess()
            }
        )
    }

    /// The End picker shows the last day included; the draft stores the
    /// exclusive instant after it.
    private var lastDayBinding: Binding<Date> {
        Binding(
            get: { model.export.draft.lastCustomDay() },
            set: { model.export.draft.setLastCustomDay($0) }
        )
    }

    @ViewBuilder private func noticeSection(_ notice: ExportModel.Notice) -> some View {
        Section {
            switch notice {
            case .cancelled:
                Label("Export cancelled. Nothing was kept.", systemImage: "xmark.circle")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            case .failed(let copy):
                VStack(alignment: .leading, spacing: 8) {
                    Label(copy.title, systemImage: "exclamationmark.triangle.fill")
                        .font(.headline)
                        .foregroundStyle(.orange)
                    Text(copy.message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    ForEach(Array(copy.issues.prefix(Self.issueLimit).enumerated()), id: \.offset) { _, issue in
                        IssueRow(issue: issue)
                    }
                    if copy.issues.count > Self.issueLimit {
                        Text("and \(copy.issues.count - Self.issueLimit) more.", comment: "Ends a list of problems")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if copy.suggestion == .healthAccess {
                        // The app's own page in Settings; Health permissions
                        // have no deep link of their own, and the message
                        // above names the path.
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: - Running

    @ViewBuilder private func runningSections(_ progress: ExportProgress) -> some View {
        let draft = model.export.runningDraft ?? model.export.draft
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label("Creating your export", systemImage: "doc.badge.arrow.up")
                    .font(.title3.weight(.semibold))
                Text(verbatim: "\(draft.format.title)\(draft.zipped || draft.selection().writesWorkoutFiles ? " · ZIP" : "") · \(draft.rangeLabel())")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
            ProgressBanner(
                title: progress.phase.label,
                subtitle: progress.currentType.map(HealthTypeCatalog.localizedName(for:)) ?? "",
                reservesSubtitleSpace: true,
                fraction: nil)
            // Always here, so Cancel Export below never moves.
            let started = progress.rowsWritten > 0
            // Not a lazy grid: a list measures one too short at first.
            let tiles = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            tiles {
                StatTile(label: draft.format == .csv && draft.csvOptions.layout == .dailySummary
                         ? String(localized: "Records processed", comment: "Label of a number") : String(localized: "Rows written", comment: "Label of a number"),
                         value: started ? progress.rowsWritten.shown() : "–")
                StatTile(label: String(localized: "File size"), value: started ? Int(progress.bytesWritten).byteString : "–")
            }
        }
        Section {
            Button("Cancel Export", role: .destructive) { model.export.cancel() }
        } footer: {
            Text("Keep PulsHealth open until this finishes. Your screen stays awake.")
        }
    }

    // MARK: - Finished

    /// What happened, Share, then what went wrong if anything did. The numbers
    /// have a page of their own.
    @ViewBuilder private func finishedSections(_ finished: ExportModel.Finished) -> some View {
        let result = finished.result
        let clean = result.isComplete && result.notRepresented.isEmpty && result.warnings.isEmpty

        Section {
            VStack(spacing: 6) {
                Image(systemName: clean ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(clean ? Color.green : .orange)
                    .padding(.bottom, 6)
                    .accessibilityHidden(true)
                Text(clean ? "Export complete" : result.isComplete ? "Exported with omissions" : "Export incomplete")
                    .font(.title2.bold())
                Text(summary(result)).foregroundStyle(.secondary)
                if !result.isComplete {
                    Text("Some of your data could not be read. What is missing is listed below.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .padding(.top, 6)
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .accessibilityElement(children: .combine)
            .listRowBackground(Color.clear)
        }

        shareSection(finished)

        if !result.isComplete {
            Section {
                // iOS 27 limited history access: read in full, but only from
                // a recent date. One row for all of them — a permission
                // sheet limits every type it lists to the same date.
                if let limited = LimitedHistorySummary(result.limitedHistory) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(limited.typesText): only from \(limited.latest.shown(date: .abbreviated, time: .omitted))",
                             comment: "Names of health data types, then the date from which they could be read")
                            .font(.subheadline)
                        Text("Health access is limited to recent history, so iOS let PulsHealth read nothing older. Give each type Full Access under Settings → Privacy & Security → Health → PulsHealth, then export again.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(Array(result.failures.prefix(Self.issueLimit).enumerated()), id: \.offset) { _, issue in
                    IssueRow(issue: issue)
                }
                if result.failures.count > Self.issueLimit {
                    Text("and \(result.failures.count - Self.issueLimit) more, all listed in the manifest file.", comment: "Ends a list of data types that could not be read")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(result.unmappableSamples.sorted(by: { $0.key < $1.key }), id: \.key) { type, count in
                    IssueRow(issue: ExportIssue(
                        type: type,
                        message: String(localized: "\(count) samples could not be converted to the type's unit and are in no file. This is a bug in PulsHealth. Please report it.")))
                }
            } header: {
                Text("Not exported")
            } footer: {
                if result.failures.isEmpty && result.unmappableSamples.isEmpty {
                    // Only the limited history above: nothing failed.
                    EmptyView()
                } else if finished.wasBackgrounded {
                    Text("PulsHealth left the foreground during this export. If the iPhone locked, Health data became unreadable from that moment, which is the usual cause of the failures above. Keep the app open and export again.")
                } else {
                    Text("A type iOS never showed in the Health permission sheet fails here too. Check Settings → Privacy & Security → Health → PulsHealth, then export again.")
                }
            }
        }

        let left = ExportDataset.allCases.filter { result.notRepresented[$0, default: 0] > 0 }
        if !left.isEmpty {
            CardSection(
                String(localized: "Not in a CSV export", comment: "Card title: what the CSV files leave out"),
                subtitle: String(localized: "These don’t fit in a table, so CSV leaves them out. Choose JSON or JSONL to include them.")
            ) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(left, id: \.self) { dataset in
                        LabeledContent(
                            dataset.displayName, value: result.notRepresented[dataset, default: 0].shown())
                            .font(.subheadline)
                    }
                }
            }
        }

        if !result.warnings.isEmpty {
            Section {
                DisclosureGroup("\(result.warnings.count) warnings") {
                    ForEach(Array(result.warnings.enumerated()), id: \.offset) { _, issue in
                        IssueRow(issue: issue)
                    }
                }
            } footer: {
                Text("Exported, but something is missing, such as a workout’s route.")
            }
        }

        Section {
            NavigationLink("Details") { ExportDetailsView(finished: finished) }
        }
    }

    /// "23 rows · 3 files · 5 KB"
    private func summary(_ result: ExportResult) -> String {
        [
            String(localized: "\(result.writtenRows) rows", comment: "How many table rows the export has"),
            result.archive == nil
                ? String(localized: "\(result.files.count) files", comment: "How many files the export has")
                : String(localized: "1 ZIP file"),
            Int(result.totalBytes).byteString,
        ].joined(separator: " · ")
    }

    private func shareSection(_ finished: ExportModel.Finished) -> some View {
        Section {
            Button {
                sharing = true
            } label: {
                // Not a Label: a list tints its icon blue, unseen on this
                // button, and cuts its text at the largest sizes.
                HStack(spacing: 10) {
                    Image(systemName: "square.and.arrow.up").accessibilityHidden(true)
                    Text("Share or Save to Files")
                }
                .frame(maxWidth: .infinity)
            }
            .filledButtonStyle()
            // Not `ShareLink`: it has no completion callback, and the
            // promise that the staged files go once they have been shared
            // needs one (`ActivitySheet`).
            .background(
                ActivitySheet(isPresented: $sharing, items: finished.result.files) { completed in
                    let qualifies = completed && finished.result.isComplete
                        && finished.result.writtenRows > 0
                    model.export.shareFinished(completed: completed)
                    if qualifies { model.reviews.offer(.export) }
                })
            // Deletes the files, so it asks first. After an incomplete export
            // the selection is still there to run again.
            Button {
                confirmNewExport = true
            } label: {
                Text(finished.result.isComplete ? "New Export" : "Try Again").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        .listRowSeparator(.hidden)
    }

    /// Rows shown before "and N more". A selection of eighty types that all
    /// fail the same way (a locked phone) should not push Share off the screen.
    private static let issueLimit = 8
}

/// Workouts are their own thing to export: one row that says what is in.
struct ExportWorkoutsRow: View {
    let draft: ExportDraft
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let extras: String? = switch (draft.includeWorkoutRoutes, draft.includeWorkoutEnhancedData) {
        case (true, true): String(localized: "With routes, heart rate, and laps", comment: "What the export adds to each workout")
        case (true, false): String(localized: "With routes", comment: "What the export adds to each workout")
        case (false, true): String(localized: "With heart rate and laps", comment: "What the export adds to each workout")
        case (false, false): nil
        }
        let files = draft.includeWorkoutFiles
            ? String(localized: "A file for each workout", comment: "What the export adds") : nil
        let included = draft.types.contains(HealthTypeCatalog.workoutIdentifier)
        // The largest text sizes leave no room for a title and its state on one line.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 8))
        HStack(spacing: 14) {
            TypeIcon(symbol: "figure.run", color: .teal, size: .small)
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Workouts")
                    if included, extras != nil || files != nil {
                        Text([extras, files].compactMap { $0 }.joined(separator: "\n"))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(included ? "On" : "Off", comment: "Whether workouts are part of the export").foregroundStyle(.secondary)
            }
        }
    }
}

/// Export → Details: the numbers of a finished export.
private struct ExportDetailsView: View {
    let finished: ExportModel.Finished

    var body: some View {
        let result = finished.result
        let selection = finished.draft.selection()
        let included = String(localized: "Included", comment: "Workouts, or a part of them, are in the export")
        // Written rows, not `rowCounts`: what CSV has no file for is listed on
        // the page before as left out, and must not be listed here as exported.
        let written = ExportDataset.allCases.filter { result.writtenRowCounts[$0, default: 0] > 0 }
        List {
            Section("Chosen") {
                LabeledContent("Range", value: finished.rangeLabel)
                let rawTypes = selection.types.subtracting([HealthTypeCatalog.workoutIdentifier])
                if !rawTypes.isEmpty {
                    LabeledContent("Raw Samples", value: rawTypes.count.shown())
                }
                if !selection.aggregates.isEmpty {
                    LabeledContent("Aggregates", value: selection.aggregates.count.shown())
                }
                if selection.types.contains(HealthTypeCatalog.workoutIdentifier) {
                    LabeledContent("Workouts", value: included)
                    if result.workoutFileCount > 0 {
                        LabeledContent("Workout files", value: result.workoutFileCount.shown())
                    }
                    if selection.includeWorkoutRoutes { LabeledContent("Workout route", value: included) }
                    if selection.includeWorkoutEnhancedData {
                        LabeledContent("Heart rate, speed and laps", value: included)
                    }
                }
            }
            if !written.isEmpty {
                Section("Rows") {
                    ForEach(written, id: \.self) { dataset in
                        LabeledContent(
                            dataset.displayName, value: result.writtenRowCounts[dataset, default: 0].shown())
                    }
                }
            }
            Section("Files") {
                LabeledContent("Format", value: result.format.title)
                if result.format == .csv {
                    LabeledContent("Layout", value: finished.draft.csvOptions.layout.title)
                }
                if let archive = result.archive {
                    LabeledContent("Files in the ZIP", value: archive.entries.count.shown(.number.grouping(.never)))
                    LabeledContent("Unzipped", value: Int(archive.contentBytes).byteString)
                } else {
                    LabeledContent("Files", value: result.files.count.shown(.number.grouping(.never)))
                }
                LabeledContent("Size", value: Int(result.totalBytes).byteString)
                LabeledContent("Time taken", value: result.duration.shortDuration)
            }
        }
        .navigationTitle("Details")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Export → Workouts: everything about workouts in one place. The same draft
/// the data types picker edits, so the two always agree.
private struct ExportWorkoutsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var export = model.export
        let included = Binding(
            get: { export.draft.types.contains(HealthTypeCatalog.workoutIdentifier) },
            set: { on in
                if on {
                    export.draft.types.insert(HealthTypeCatalog.workoutIdentifier)
                } else {
                    export.draft.types.remove(HealthTypeCatalog.workoutIdentifier)
                }
            })
        Form {
            Section {
                Toggle("Include workouts", isOn: included)
            }
            Section("Add to each workout") {
                Toggle(isOn: $export.draft.includeWorkoutRoutes) {
                    HStack(spacing: 14) {
                        TypeIcon(symbol: "map.fill", color: .green, size: .small)
                        Text("Route")
                    }
                }
                Toggle(isOn: $export.draft.includeWorkoutEnhancedData) {
                    HStack(spacing: 14) {
                        TypeIcon(symbol: "waveform.path.ecg", color: .pink, size: .small)
                        HStack(spacing: 6) {
                            Text("Heart rate, speed and laps").layoutPriority(1)
                            EnhancedWorkoutInfoButton(note: String(localized: "Makes the export larger."))
                        }
                    }
                }
            }
            .disabled(!included.wrappedValue)
            Section {
                Toggle(isOn: $export.draft.includeWorkoutFiles) {
                    HStack(spacing: 14) {
                        TypeIcon(symbol: "point.bottomleft.forward.to.point.topright.scurvepath.fill", color: .orange, size: .small)
                        HStack(spacing: 6) {
                            Text("One GPX file each").layoutPriority(1)
                            DetailsButton(label: String(localized: "Workout files")) {
                                Text("Adds a file for every workout that apps like Strava and Garmin Connect can open, with its route and heart rate.")
                                Text("A workout without a route becomes a TCX file.")
                                Text("The export is then always a ZIP file.")
                            }
                        }
                    }
                }
            } header: {
                Text("For Strava, Garmin and others")
            }
            .disabled(!included.wrappedValue)
        }
        .navigationTitle("Workouts")
    }
}

/// One failure or warning: the type's name, then the reason.
private struct IssueRow: View {
    let issue: ExportIssue

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let name = issue.type.map(HealthTypeCatalog.localizedName(for:)) {
                Text(name).font(.subheadline)
            }
            Text(issue.message)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// `UIActivityViewController`, presented from an invisible anchor behind the
/// Share button.
///
/// SwiftUI's `ShareLink` would be less code, but it never says what happened:
/// there is no callback when the sheet closes, let alone whether anything was
/// done with the files. `completionWithItemsHandler` reports both, and
/// `completed == true` is the only signal the app gets that the files have
/// been handed over and the staged copy can go.
///
/// Presented by a child view controller rather than wrapped in `.sheet`: a
/// share sheet inside a SwiftUI sheet is a sheet in a sheet, and on iPad —
/// which the app ships for — it must be a popover with a source view, or UIKit
/// raises an exception. The anchor supplies that view.
struct ActivitySheet: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let items: [URL]
    let onFinish: (_ completed: Bool) -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        let anchor = UIViewController()
        anchor.view.backgroundColor = .clear
        anchor.view.isUserInteractionEnabled = false
        return anchor
    }

    func updateUIViewController(_ anchor: UIViewController, context: Context) {
        // SwiftUI calls this for any state change; present once per request.
        guard isPresented, anchor.presentedViewController == nil, anchor.view.window != nil else { return }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        // Copy would put a file URL on the pasteboard and report success; the
        // staged file is then deleted and the paste finds nothing. It is also
        // the one activity that would park health data on a clipboard other
        // devices can read.
        sheet.excludedActivityTypes = [.copyToPasteboard]
        sheet.popoverPresentationController?.sourceView = anchor.view
        sheet.popoverPresentationController?.sourceRect = anchor.view.bounds
        let isPresented = $isPresented
        let onFinish = onFinish
        sheet.completionWithItemsHandler = { _, completed, _, _ in
            // Called for every way the sheet closes, a swipe-away included
            // (`completed == false`), and only after the chosen activity has
            // finished with the items.
            MainActor.assumeIsolated {
                isPresented.wrappedValue = false
                onFinish(completed)
            }
        }
        anchor.present(sheet, animated: true)
    }
}

#if DEBUG
import SwiftUI
import PulsHealthSync

/// TRIAL, debug builds only: other ways to build an export, to compare on a
/// phone. Each edits the same `ExportModel.draft` and creates real files, so
/// only the builder differs. Remove this file, and its uses in `ExportView`,
/// once one is chosen. `-export.trial oneList` opens one from a script.
enum ExportTrial: String, CaseIterable, Identifiable {
    case current, readyMade, oneList, preview

    static let key = "export.trial"
    var id: Self { self }

    var title: String {
        switch self {
        case .current: "As it is now"
        case .readyMade: "Ready-made"
        case .oneList: "One list"
        case .preview: "Sentence and preview"
        }
    }

    /// The button stays in view, instead of ending the list.
    var hasBar: Bool { self == .oneList || self == .preview }
}

/// Which design Export shows, in its toolbar.
struct ExportTrialMenu: View {
    @AppStorage(ExportTrial.key) private var trial = ExportTrial.oneList

    var body: some View {
        Menu {
            Picker("Export design", selection: $trial) {
                ForEach(ExportTrial.allCases) { Text($0.title).tag($0) }
            }
        } label: {
            Label("Export design", systemImage: "paintpalette")
        }
    }
}

private struct OpenExportPickerKey: EnvironmentKey {
    static let defaultValue: @MainActor (DataPart) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Pushes the picker from a word in a sentence, which can't be a list's link.
    var openExportPicker: @MainActor (DataPart) -> Void {
        get { self[OpenExportPickerKey.self] }
        set { self[OpenExportPickerKey.self] = newValue }
    }
}

struct ExportTrialSections: View {
    let trial: ExportTrial

    var body: some View {
        switch trial {
        case .current: EmptyView()
        case .readyMade: ReadyMadeExports()
        case .oneList: OneListExport()
        case .preview: PreviewExport()
        }
    }
}

/// How much of every type goes in the file.
enum ExportDetail: CaseIterable, Identifiable {
    case raw, daily, both
    var id: Self { self }

    var title: String {
        switch self {
        case .raw: "Raw Samples"
        case .daily: "daily Aggregates"
        case .both: "Raw Samples and daily Aggregates"
        }
    }
}

private func canAggregate(_ type: String) -> Bool { AggregateConfig.dailyDefault(for: type) != nil }

private extension AppModel {
    var exported: [HealthTypeDescriptor] { chosenData(.export) }

    /// One answer for the whole export; raw while nothing is chosen.
    var exportDetail: ExportDetail {
        let aggregated = aggregateList(.export).typeIdentifiers
        if aggregated.isEmpty { return .raw }
        return rawTypes(.export).contains(where: canAggregate) ? .both : .daily
    }

    /// A type that has no aggregates always goes in raw.
    func setExportDetail(_ detail: ExportDetail) {
        let ids = exported.map(\.identifier)
        var list = AggregateList(export.draft.aggregates)
        if detail == .raw { list.configs = [] } else { list.addDailyDefaults(for: ids) }
        export.draft.aggregates = list.configs
        export.draft.types = Set(detail == .daily ? ids.filter { !canAggregate($0) } : ids)
    }
}

// MARK: - Shared rows

/// The range and the file, one row each.
private struct ExportSettingRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var export = model.export
        // The whole row opens the menu, like the File picker under it.
        ExportRangeMenu { range in
            LabeledContent {
                HStack(spacing: 5) {
                    Text(range)
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small).accessibilityHidden(true)
                }
                .foregroundStyle(Color.secondary)
            } label: {
                Text("Dates").foregroundStyle(Color.primary)
            }
            .contentShape(Rectangle())
        }
        ExportCustomDates()
        Picker("File", selection: $export.draft.format) {
            ForEach([ExportFormat.csv, .json, .jsonl], id: \.self) { Text($0.title).tag($0) }
        }
        if export.draft.format == .csv {
            NavigationLink { ExportOptionsView() } label: { Text("More options") }
        } else {
            Toggle("Zip into one file", isOn: $export.draft.zipped)
        }
    }
}

private struct ExportRangeMenu<Title: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder let title: (String) -> Title

    var body: some View {
        let draft = model.export.draft
        Menu {
            ForEach(ExportRange.allCases) { range in
                Button {
                    model.export.draft.customRange = false
                    model.export.draft.range = range
                    model.checkExportRangeAccess()
                } label: {
                    if !draft.customRange, draft.range == range {
                        Label(range.title, systemImage: "checkmark")
                    } else {
                        Text(range.title)
                    }
                }
            }
            Button {
                model.export.draft.customRange = true
                model.checkExportRangeAccess()
            } label: {
                if draft.customRange { Label("Custom dates", systemImage: "checkmark") } else { Text("Custom dates") }
            }
        } label: {
            title(draft.rangeLabel())
        }
    }
}

private struct ExportCustomDates: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var export = model.export
        if export.draft.customRange {
            DatePicker(
                "Start",
                selection: Binding(
                    get: { export.draft.customStart },
                    set: { export.draft.customStart = $0; model.checkExportRangeAccess() }),
                in: ...export.draft.lastCustomDay(), displayedComponents: .date)
            DatePicker(
                "End",
                selection: Binding(
                    get: { export.draft.lastCustomDay() },
                    set: { export.draft.setLastCustomDay($0) }),
                in: export.draft.customStart..., displayedComponents: .date)
        }
    }
}

private struct CreateExportButton: View {
    @Environment(AppModel.self) private var model

    private var issue: String? {
        guard model.export.draft.format == .csv else { return nil }
        return model.export.draft.csvOptions.validationIssue(for: model.export.draft.selection())
    }

    var body: some View {
        VStack(spacing: 8) {
            if !model.exportSelection.isEmpty, let issue {
                Text(issue).font(.footnote).foregroundStyle(.orange)
            }
            Button { model.startExport() } label: { Text("Create Export").frame(maxWidth: .infinity) }
                .filledButtonStyle()
                .controlSize(.large)
                .disabled(model.exportSelection.isEmpty || model.exportBlockedByBackfill || issue != nil)
        }
    }
}

/// Create Export, always in reach, over what it will make.
struct ExportTrialBar: View {
    @Environment(AppModel.self) private var model
    let trial: ExportTrial

    var body: some View {
        let count = model.exported.count
        VStack(spacing: 8) {
            if trial == .oneList, count > 0 {
                Text("\(count) type\(count == 1 ? "" : "s") · \(model.export.draft.rangeLabel()) · \(model.export.draft.format.title)")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            CreateExportButton()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        // Opaque: on a material the grey of a disabled button disappears.
        .background { Color(.secondarySystemGroupedBackground).ignoresSafeArea() }
        .overlay(alignment: .top) { Divider() }
    }
}

// MARK: - Ready-made: start from what the file is for

private enum ReadyMade: CaseIterable, Identifiable {
    case summary, workouts, heart, sleep, everything
    var id: Self { self }

    var title: String {
        switch self {
        case .summary: "Daily summary"
        case .workouts: "Workouts"
        case .heart: "Heart"
        case .sleep: "Sleep"
        case .everything: "Everything"
        }
    }

    var subtitle: String {
        switch self {
        case .summary: "One row per day, for a spreadsheet"
        case .workouts: "With routes, heart rate and laps"
        case .heart: "Every heart reading"
        case .sleep: "Stages, breathing and wrist temperature"
        case .everything: "All \(HealthTypeCatalog.all.count) types, every reading"
        }
    }

    var symbol: String {
        switch self {
        case .summary: "tablecells"
        case .workouts: "figure.run"
        case .heart: "heart.fill"
        case .sleep: "bed.double.fill"
        case .everything: "square.stack.3d.up.fill"
        }
    }

    var color: Color {
        switch self {
        case .summary: .blue
        case .workouts: HealthTypeDescriptor.Group.workouts.color
        case .heart: HealthTypeDescriptor.Group.heart.color
        case .sleep: HealthTypeDescriptor.Group.sleep.color
        case .everything: .indigo
        }
    }

    /// Replaces the selection; the dates stay as they were.
    func fill(_ draft: inout ExportDraft) {
        draft.types = []
        draft.aggregates = []
        draft.includeWorkoutRoutes = false
        draft.includeWorkoutEnhancedData = false
        if draft.csvOptions.layout == .dailySummary { draft.csvOptions.layout = .datasets }
        switch self {
        case .summary:
            for type in TypePresets.common.sorted() { AggregateConfig.dailyDefault(for: type).map { draft.aggregates.append($0) } }
            draft.format = .csv
            draft.csvOptions.layout = .dailySummary
            draft.csvOptions.readableTypeNames = true
        case .workouts:
            draft.types = [HealthTypeCatalog.workoutIdentifier]
            draft.includeWorkoutRoutes = true
            draft.includeWorkoutEnhancedData = true
        case .heart:
            draft.types = Set(HealthTypeCatalog.all.filter { $0.group == .heart }.map(\.identifier))
        case .sleep:
            draft.types = Set(HealthTypeCatalog.all.filter { $0.group == .sleep }.map(\.identifier)).union([
                "HKQuantityTypeIdentifierRespiratoryRate", "HKQuantityTypeIdentifierOxygenSaturation",
                "HKQuantityTypeIdentifierAppleSleepingWristTemperature",
            ])
        case .everything:
            draft.types = Set(HealthTypeCatalog.all.map(\.identifier))
            draft.includeWorkoutRoutes = true
            draft.includeWorkoutEnhancedData = true
        }
    }
}

private struct ReadyMadeExports: View {
    /// Your own selection, put aside while a ready-made one is open.
    @State private var own: ExportDraft?

    var body: some View {
        Section("Ready-made") {
            ForEach(ReadyMade.allCases) { choice in
                NavigationLink { ReadyMadeExportView(choice: choice, own: $own) } label: {
                    row(choice.title, choice.subtitle, symbol: choice.symbol, color: choice.color)
                }
            }
        }
        Section {
            NavigationLink { ReadyMadeExportView(choice: nil, own: $own) } label: {
                row("Your own", "Choose the types yourself", symbol: "slider.horizontal.3", color: .gray)
            }
        }
    }

    private func row(_ title: String, _ subtitle: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 14) {
            TypeIcon(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

/// One ready-made export, open to change before it is created.
private struct ReadyMadeExportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let choice: ReadyMade?
    @Binding var own: ExportDraft?
    @State private var filled = false

    var body: some View {
        List {
            Section("Data") {
                let names = model.exported.map(\.displayName)
                if !names.isEmpty {
                    Text(names.prefix(6).joined(separator: ", ")
                        + (names.count > 6 ? " and \(names.count - 6) more" : ""))
                }
                NavigationLink {
                    HealthDataPicker(scope: .export, adds: choice == .summary ? .daily : .raw)
                } label: {
                    Text(names.isEmpty ? "Choose data" : "Add or remove data").foregroundStyle(Color.accentColor)
                }
            }
            Section("File") { ExportSettingRows() }
            Section {
                CreateExportButton()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }
        }
        .listSectionSpacing(.compact)
        .navigationTitle(choice?.title ?? "Your own")
        // Once: coming back from More options keeps what was changed here.
        .onAppear {
            guard !filled else { return }
            filled = true
            // Always from your own, so that one ready-made never changes the next.
            var draft = own ?? model.export.draft
            if let choice {
                own = draft
                choice.fill(&draft)
            } else {
                own = nil
            }
            model.export.draft = draft
        }
        // The progress is on the page under this one.
        .onChange(of: model.export.isRunning) { _, running in if running { dismiss() } }
    }
}

// MARK: - One list: every type once, with how much of it

private struct OneListExport: View {
    @Environment(AppModel.self) private var model
    @State private var showsAll = false

    var body: some View {
        let chosen = model.exported
        // A long list would push the dates off the screen.
        let shown = showsAll || chosen.count <= 6 ? chosen : Array(chosen.prefix(5))
        Section("Data") {
            ForEach(shown) { type in
                LinkDataRow(icon: TypeIcon(type), name: type.displayName, detail: detail(type))
            }
            .onDelete { offsets in model.removeData(offsets.map { shown[$0].identifier }, from: .export) }
            if shown.count < chosen.count {
                Button("Show All \(chosen.count)") { withAnimation { showsAll = true } }
            }
            NavigationLink { HealthDataPicker(scope: .export) } label: {
                Text(chosen.isEmpty ? "Choose data" : "Add or remove data").foregroundStyle(Color.accentColor)
            }
            if chosen.isEmpty {
                Button("Use Common Set") { model.addData(Array(TypePresets.common), as: .raw, to: .export) }
            }
        }
        Section("File") { ExportSettingRows() }
    }

    private func detail(_ type: HealthTypeDescriptor) -> String {
        let draft = model.export.draft
        let extras = type.identifier != HealthTypeCatalog.workoutIdentifier ? [] : [
            draft.includeWorkoutRoutes ? "route" : nil,
            draft.includeWorkoutEnhancedData ? "heart rate and laps" : nil,
        ].compactMap { $0 }
        return ([model.dataSummary(type.identifier, in: .export)] + extras).joined(separator: ", ")
    }
}

// MARK: - Sentence and preview: say it, and see the file

private struct PreviewExport: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openExportPicker) private var openPicker
    /// Before anything is chosen there is no draft to keep it in.
    @State private var startingDetail = ExportDetail.raw

    private var detail: ExportDetail {
        model.exported.isEmpty ? startingDetail : model.exportDetail
    }

    var body: some View {
        @Bindable var export = model.export
        Section {
            WordFlow(spacing: 8) {
                word("Export")
                Button { openPicker(detail == .daily ? .daily : .raw) } label: { chip(what) }
                word("as")
                Menu {
                    ForEach(ExportDetail.allCases) { choice in Button(choice.title.capitalizedFirst) { set(choice) } }
                } label: { chip(detail.title) }
                word("from")
                ExportRangeMenu { chip($0 == "All time" ? "all time" : $0.replacingOccurrences(of: "Last", with: "the last")) }
                word("in a")
                Menu {
                    Picker("File", selection: $export.draft.format) {
                        ForEach([ExportFormat.csv, .json, .jsonl], id: \.self) { Text($0.title).tag($0) }
                    }
                } label: { chip("\(export.draft.format.title) file") }
            }
            .buttonStyle(.borderless)
            .padding(.vertical, 10)
            ExportCustomDates()
        }
        Section {
            let chosen = Set(model.exported.map(\.identifier))
            if detail != .daily { ExportFilePreview(draft: export.draft, detail: .raw, chosen: chosen) }
            if detail != .raw { ExportFilePreview(draft: export.draft, detail: .daily, chosen: chosen) }
            if export.draft.format == .csv {
                NavigationLink { ExportOptionsView() } label: { Text("More options") }
            } else {
                Toggle("Zip into one file", isOn: $export.draft.zipped)
            }
        } header: {
            Text("The file, with example values")
        }
    }

    private var what: String {
        let names = model.exported.map(\.displayName)
        switch names.count {
        case 0: return "choose data"
        case 1, 2: return names.joined(separator: " and ")
        case HealthTypeCatalog.all.count: return "everything"
        default: return "\(names[0]), \(names[1]) and \(names.count - 2) more"
        }
    }

    private func set(_ detail: ExportDetail) {
        startingDetail = detail
        model.setExportDetail(detail)
    }

    private func word(_ text: String) -> some View {
        Text(text).font(.title3).padding(.vertical, 6)
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.title3.weight(.semibold))
            .foregroundStyle(Color.accentColor)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// The first rows of the file, with the columns and dates it will have.
private struct ExportFilePreview: View {
    let draft: ExportDraft
    let detail: ExportDetail
    let chosen: Set<String>

    /// Invented readings: type, value, unit, minutes ago.
    private static let examples: [(type: String, value: String, unit: String, minutes: Int)] = [
        ("HKQuantityTypeIdentifierHeartRate", "62", "count/min", 4),
        ("HKQuantityTypeIdentifierStepCount", "412", "count", 18),
        ("HKQuantityTypeIdentifierActiveEnergyBurned", "18.4", "kcal", 25),
        ("HKQuantityTypeIdentifierRestingHeartRate", "54", "count/min", 300),
        ("HKQuantityTypeIdentifierBodyMass", "71.5", "kg", 600),
        ("HKQuantityTypeIdentifierOxygenSaturation", "0.97", "%", 700),
    ]

    private var rows: [(type: String, value: String, unit: String, minutes: Int)] {
        let mine = Self.examples.filter { chosen.contains($0.type) }
        return Array((mine.isEmpty ? Self.examples : mine).prefix(3))
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            if draft.format == .csv { table } else { json }
        }
        .font(.caption.monospaced())
        .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 0))
    }

    private var table: some View {
        let columns = self.columns
        return Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
            GridRow { ForEach(columns, id: \.self) { Text($0).fontWeight(.semibold) } }
            Divider()
            ForEach(rows, id: \.type) { row in
                GridRow { ForEach(columns, id: \.self) { Text(cell($0, row)).foregroundStyle(.secondary) } }
            }
        }
        .fixedSize()
    }

    private var columns: [String] {
        detail == .daily
            ? ["type", "func", "bucketStart", "bucketEnd", "value", "unit"]
            : ["type", "unit"] + (draft.csvOptions.includeRecordIDs ? ["uuid"] : []) + ["start", "end", "value", "label", "source"]
    }

    private func cell(_ column: String, _ row: (type: String, value: String, unit: String, minutes: Int)) -> String {
        let dates = draft.csvOptions.dateFormat
        let start = Date().addingTimeInterval(-60 * Double(row.minutes))
        let today = Calendar.current.startOfDay(for: Date())
        switch column {
        case "type":
            return draft.csvOptions.readableTypeNames
                ? HealthTypeCatalog.descriptor(for: row.type)?.displayName ?? row.type
                // Shortened here only: whole, it pushes the values off the screen.
                : "\(row.type.prefix(5))…\(row.type.replacingOccurrences(of: "HKQuantityTypeIdentifier", with: ""))"
        case "unit": return row.unit
        case "uuid": return "3f0c9a52-…"
        case "start": return dates.text(for: start)
        case "end": return dates.text(for: start.addingTimeInterval(5))
        case "bucketStart": return dates.text(for: today.addingTimeInterval(-86_400))
        case "bucketEnd": return dates.text(for: today)
        case "value": return row.value
        case "func": return AggregateConfig.dailyDefault(for: row.type)?.function.rawValue ?? ""
        case "source": return "Apple Watch"
        default: return ""
        }
    }

    private var json: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows, id: \.type) { row in
                Text(#"{"type": "\#(row.type)", "value": \#(row.value), "unit": "\#(row.unit)", …}"#)
                    .foregroundStyle(.secondary)
            }
        }
        .fixedSize()
    }
}

/// Lays words and buttons out like text: left to right, then a new line.
private struct WordFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? lines.width, height: lines.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, arrange(subviews, width: bounds.width).frames) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], width: CGFloat, height: CGFloat) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width { x = 0; y += line + spacing; line = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return (frames, widest, y + line)
    }
}
#endif

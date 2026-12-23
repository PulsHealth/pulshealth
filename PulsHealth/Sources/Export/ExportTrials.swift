#if DEBUG
import SwiftUI
import PulsHealthSync

/// TRIAL, debug builds only: another way to build an export, to compare on a
/// phone. Both edit the same `ExportModel.draft` and create real files, so
/// only the builder differs. Remove this file, and its uses in `ExportView`,
/// once one is chosen. `-export.trial oneList` opens one from a script.
enum ExportTrial: String, CaseIterable, Identifiable {
    case current, oneList

    static let key = "export.trial"
    var id: Self { self }

    var title: String {
        switch self {
        case .current: "As it is now"
        case .oneList: "One list"
        }
    }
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

private extension AppModel {
    var exported: [HealthTypeDescriptor] { chosenData(.export) }
}

// MARK: - Rows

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

    var body: some View {
        let count = model.exported.count
        VStack(spacing: 8) {
            if count > 0 {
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

// MARK: - One list: every type once, with how much of it

struct OneListExport: View {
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
            draft.includeWorkoutEnhancedData ? "heart rate, speed and laps" : nil,
        ].compactMap { $0 }
        return ([model.dataSummary(type.identifier, in: .export)] + extras).joined(separator: ", ")
    }
}
#endif

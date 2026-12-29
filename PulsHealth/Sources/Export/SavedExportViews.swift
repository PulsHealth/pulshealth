import PulsHealthSync
import SwiftUI

/// Export → Save: a name and a range for what is chosen on the tab.
struct SaveExportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var name: String
    @State private var draft: ExportDraft
    @FocusState private var nameFocused: Bool

    init(draft: ExportDraft, name: String?) {
        _draft = State(initialValue: draft)
        _name = State(initialValue: name ?? "")
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(SavedExport.nameLabel, text: $name)
                        .focused($nameFocused)
                        .submitLabel(.done)
                }
                Section {
                    SavedRangePicker(draft: $draft)
                    LabeledContent("Data", value: draft.contentSummary)
                    LabeledContent("Format", value: draft.format.title)
                }
            }
            .navigationTitle("Save Export")
            // Between two buttons of the largest text there is no room for it.
            .navigationBarTitleDisplayMode(typeSize.isAccessibilitySize ? .large : .inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        model.export.save(draft, as: trimmedName)
                        dismiss()
                    }
                    .disabled(trimmedName.isEmpty)
                }
            }
            .onAppear { nameFocused = name.isEmpty }
        }
        .presentationDetents([.medium, .large])
    }
}

/// The ranges of the Export tab, and the dates of a range chosen there.
private struct SavedRangePicker: View {
    @Binding var draft: ExportDraft

    var body: some View {
        Picker("Range", selection: Binding(
            get: { draft.customRange ? nil : draft.range },
            set: { range in
                draft.customRange = range == nil
                if let range { draft.range = range }
            })
        ) {
            ForEach(ExportRange.allCases) { Text($0.title).tag(ExportRange?.some($0)) }
            if draft.customRange { Text(draft.rangeLabel()).tag(ExportRange?.none) }
        }
    }
}

/// The drawer behind the bookmark: a tap on the arrow makes the export, one on
/// its name opens what it holds.
struct SavedExportsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.export.saved) { export in
                        NavigationLink(value: export.id) { row(export) }
                    }
                    .onDelete { offsets in
                        offsets.map { model.export.saved[$0].id }.forEach(model.export.deleteSaved)
                    }
                } footer: {
                    if model.exportBlockedByBackfill { Text("You can export once your history has been sent.") }
                }
            }
            .overlay {
                if model.export.saved.isEmpty {
                    ContentUnavailableView("No Saved Exports", systemImage: "bookmark")
                }
            }
            .navigationTitle("Saved Exports")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: SavedExport.ID.self) { id in
                if let export = model.export.saved.first(where: { $0.id == id }) { SavedExportView(export: export) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ export: SavedExport) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: export.name)
                Text([export.draft.contentSummary, export.draft.rangeLabel()].joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                model.export.closeSaved(thenRun: export)
            } label: {
                Image(systemName: "square.and.arrow.up").font(.body.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .disabled(model.exportBlockedByBackfill)
            .accessibilityLabel(Text("Create \(export.name)", comment: "For VoiceOver: makes the saved export with this name"))
        }
        .padding(.vertical, 2)
    }
}

/// One saved export: its name and range to change here, its data on the tab.
private struct SavedExportView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var export: SavedExport
    @State private var confirmDelete = false

    var body: some View {
        let draft = export.draft
        Form {
            Section {
                TextField(SavedExport.nameLabel, text: $export.name).submitLabel(.done)
                SavedRangePicker(draft: $export.draft)
            }
            Section {
                let types = names(draft.types.subtracting([HealthTypeCatalog.workoutIdentifier]))
                if !types.isEmpty { ChosenDataRow(title: String(localized: "Raw Samples", comment: "Every single reading, as opposed to aggregates"), names: types, symbol: "waveform.path.ecg", color: .red) }
                let aggregates = names(Set(draft.aggregates.map(\.typeIdentifier)))
                if !aggregates.isEmpty { ChosenDataRow(title: String(localized: "Aggregates", comment: "Totals and averages per hour, day and so on"), names: aggregates, symbol: "chart.bar.fill", color: .orange) }
                if draft.types.contains(HealthTypeCatalog.workoutIdentifier) { ExportWorkoutsRow(draft: draft) }
                LabeledContent("Format", value: draft.format.title)
                Button("Change Data or Format") { model.export.edit(export) }
                    .disabled(model.export.isRunning)
            }
            Section {
                Button("Delete Saved Export", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle(Text(verbatim: export.name))
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: export) { _, changed in
            var changed = changed
            changed.name = changed.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !changed.name.isEmpty { model.export.update(changed) }
        }
        .alert("Delete this saved export?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                dismiss()
                model.export.deleteSaved(export.id)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Files you made with it are kept.")
        }
    }

    private func names(_ identifiers: Set<String>) -> [String] {
        HealthTypeCatalog.all.filter { identifiers.contains($0.identifier) }.map(\.localizedName)
    }
}

extension ExportDraft {
    /// "Workouts", "3 types" or "3 types and workouts".
    var contentSummary: String {
        let count = types.union(aggregates.map(\.typeIdentifier)).subtracting([HealthTypeCatalog.workoutIdentifier]).count
        let workouts = types.contains(HealthTypeCatalog.workoutIdentifier) ? String(localized: "Workouts") : nil
        return [count > 0 ? String(localized: "\(count) types", comment: "How many types of health data") : nil, workouts]
            .compactMap { $0 }.joinedByCommas
    }
}

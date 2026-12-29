import SwiftUI
import PulsHealthSync

/// Export → More options: how a CSV export writes what was selected. Remembered
/// between launches (`ExportModel.savedOptions`), unlike the selection itself.
struct ExportOptionsView: View {
    @Environment(AppModel.self) private var model
    /// One moment for all three examples, fixed while the page is open.
    @State private var example = Date()

    var body: some View {
        @Bindable var export = model.export
        Form {
            Section("Dates") {
                Picker("Dates", selection: $export.draft.csvOptions.dateFormat) {
                    ForEach(ExportCSVDateFormat.allCases) { format in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(format.title)
                            Text(format.text(for: example))
                                .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .tag(format)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            }
            Section {
                Toggle("Readable type names", isOn: $export.draft.csvOptions.readableTypeNames)
                Toggle("Record IDs", isOn: $export.draft.csvOptions.includeRecordIDs)
                Toggle("Source and device details", isOn: $export.draft.csvOptions.includeSourceDetails)
                Toggle("Sample metadata", isOn: $export.draft.csvOptions.includeMetadata)
            } header: {
                header(String(localized: "Columns", comment: "Section title: the columns of a table"), about: String(localized: "About columns")) {
                    explanation(
                        String(localized: "Readable type names"),
                        String(
                            localized: "Writes “Heart Rate” instead of HKQuantityTypeIdentifierHeartRate.",
                            comment: "The file is written in English, so leave “Heart Rate” as it is"))
                    explanation(
                        String(localized: "Record IDs"),
                        String(localized: "Apple Health’s ID for each reading. Workouts always keep theirs."))
                    explanation(
                        String(localized: "Source and device details"),
                        String(localized: "The app and device behind each reading."))
                    explanation(
                        String(localized: "Sample metadata"),
                        String(localized: "Everything else Apple Health stores with a reading, as JSON."))
                }
            }
            Section {
                Picker("Layout", selection: $export.draft.csvOptions.layout) {
                    ForEach(ExportCSVLayout.allCases) { Text($0.title).tag($0) }
                }
                Picker("Split large tables", selection: $export.draft.csvOptions.rowsPerFile) {
                    Text("Off", comment: "Large tables are not split").tag(Int?.none)
                    Text(String(localized: "100,000 rows")).tag(Int?.some(100_000))
                    Text(String(localized: "1,000,000 rows")).tag(Int?.some(1_000_000))
                }
                Toggle("Zip into one file", isOn: $export.draft.zipped)
            } header: {
                header(String(localized: "Files"), about: String(localized: "About files")) {
                    ForEach(ExportCSVLayout.allCases) { explanation($0.title, $0.explanation) }
                    explanation(
                        String(localized: "Split large tables"),
                        String(localized: "Starts a new file after this many rows. Every file repeats the header."))
                }
            }
        }
        .navigationTitle("More options")
        .keepsLargeTitle()
    }

    private func header(
        _ title: String, about label: String, @ViewBuilder content: @escaping () -> some View
    ) -> some View {
        HStack {
            Text(title)
            Spacer()
            DetailsButton(label: label, content: content).textCase(nil)
        }
    }

    private func explanation(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).fontWeight(.semibold)
            Text(text).foregroundStyle(.secondary)
        }
    }
}

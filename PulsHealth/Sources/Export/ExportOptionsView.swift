import SwiftUI
import PulsHealthSync

/// How a file is written, on the Export tab and on a request for a file.
struct ExportFormatSection: View {
    @Binding var format: ExportFormat
    @Binding var options: ExportCSVOptions
    /// Nil where the file is one ZIP either way.
    var zipped: Binding<Bool>?

    var body: some View {
        Section {
            Picker("Format", selection: $format) {
                ForEach([ExportFormat.csv, .json, .jsonl], id: \.self) { format in
                    Text(format.title).tag(format)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            // Same height for every format: JSON has nothing else to choose.
            if format == .csv {
                NavigationLink("More options") { ExportOptionsView(options: $options, zipped: zipped) }
            } else if let zipped {
                Toggle("Zip into one file", isOn: zipped)
            }
        } header: {
            Text("Format")
        } footer: {
            if let explanation { Text(explanation) }
        }
    }

    private var explanation: String? {
        switch format {
        case .csv: nil
        case .json: String(localized: "One file with every detail.")
        case .jsonl: String(localized: "One record per line, for large exports.")
        }
    }
}

/// Export → More options: how a CSV file holds what was selected. The Export
/// tab's are remembered between launches (`ExportModel.savedOptions`), unlike
/// the selection itself; a request's are its own.
struct ExportOptionsView: View {
    @Binding var options: ExportCSVOptions
    /// Nil where the file is one ZIP either way.
    var zipped: Binding<Bool>?
    /// One moment for all three examples, fixed while the page is open.
    @State private var example = Date()

    var body: some View {
        Form {
            Section("Dates") {
                Picker("Dates", selection: $options.dateFormat) {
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
                Toggle("Readable type names", isOn: $options.readableTypeNames)
                Toggle("Record IDs", isOn: $options.includeRecordIDs)
                Toggle("Source and device details", isOn: $options.includeSourceDetails)
                Toggle("Sample metadata", isOn: $options.includeMetadata)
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
                Picker("Layout", selection: $options.layout) {
                    ForEach(ExportCSVLayout.allCases) { Text($0.title).tag($0) }
                }
                Picker("Split large tables", selection: $options.rowsPerFile) {
                    Text("Off", comment: "Large tables are not split").tag(Int?.none)
                    Text(String(localized: "100,000 rows")).tag(Int?.some(100_000))
                    Text(String(localized: "1,000,000 rows")).tag(Int?.some(1_000_000))
                }
                if let zipped { Toggle("Zip into one file", isOn: zipped) }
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

import SwiftUI
import PulsHealthSync

/// A request for a file: what it asks for, then the file being made, then what
/// became of it. The wording is `DataRequest`'s; what the button does is
/// `DataRequestModel.start`.
struct FulfillDataRequestView: View {
    @Environment(AppModel.self) private var model
    @State private var showsPrivacyDetails = false

    private var requests: DataRequestModel { model.dataRequests }
    /// `start` asks for the current one again before it reads anything.
    private var policy: SyncAccessPolicy { model.subscriptions.hasPro ? .unrestricted : .free }
    private var isOver: Bool { requests.receipt != nil || requests.handedOff }

    var body: some View {
        // One container for every stage, so the share sheet keeps its anchor.
        ZStack {
            if let request = requests.pending {
                if isOver || requests.result != nil {
                    FileRequestOutcome(request: request)
                } else {
                    review(request)
                }
            }
        }
        .navigationTitle("Request")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if !isOver {
                    Button("Cancel") { requests.close() }.disabled(requests.isBusy || requests.sharing)
                }
            }
        }
        .interactiveDismissDisabled(requests.isBusy || requests.sharing)
        .background(ActivitySheet(
            isPresented: Binding(get: { requests.sharing }, set: { if !$0 { requests.hideShare() } }),
            items: requests.result?.files ?? [], onFinish: { requests.shareFinished($0) }))
    }

    // MARK: - What it asks for

    private func review(_ request: DataRequest) -> some View {
        List {
            Group {
                LinkHeader(
                    server: request.requester, title: "Share a copy of your data?", symbol: "person.fill",
                    purpose: request.purpose, destination: request.destinationHost)
                RequestedDataSection(
                    items: request.metrics.map {
                        RequestedItem(
                            id: $0.type, type: $0.type, detail: DataRequest.detail(type: $0.type, function: $0.function))
                    },
                    includes: requests.includes, set: { requests.set($0, included: $1) })
                details(request)
                LinkPrivacyRow(identifier: "dataRequest.privacy", isPresented: $showsPrivacyDetails)
            }
            .disabled(requests.isBusy)
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .linkPrivacyDetails(isPresented: $showsPrivacyDetails, notes: request.privacyNotes())
        .safeAreaInset(edge: .bottom) {
            if requests.isBusy {
                FileProgressBar(requests: requests)
            } else {
                LinkContinueBar(
                    problem: requests.error ?? waiting, agreement: request.agreement, isBusy: false,
                    canContinue: requests.canStart && waiting == nil, identifier: "dataRequest",
                    title: request.destination == nil ? "Create File" : "Continue"
                ) {
                    requests.start(configuration: model.appliedConfig) { selection in
                        await model.requestHealthAccessForExport(selection: selection)
                    }
                }
            }
        }
    }

    private var waiting: String? {
        model.export.isRunning || model.exportBlockedByBackfill ? "Wait for the export or sync that is running to finish." : nil
    }

    @ViewBuilder private func details(_ request: DataRequest) -> some View {
        Section("How it works") {
            // Most titles repeat who asks, because the app writes them that way.
            if !request.title.localizedCaseInsensitiveContains(request.requester) {
                LabeledContent("Request", value: request.title)
            }
            LabeledContent("How often", value: "Once")
            if let range = try? request.bounds() {
                LabeledContent("Dates", value: dayRange(from: range.start, until: range.end))
                if let days = policy.historyDays, !policy.allowsExport(start: range.start) {
                    LabeledContent("Your plan", value: "Free, last \(days) days")
                    NavigationLink("See PulsHealth Pro") { ProView(context: .dataRequestHistory) }
                }
            }
            // A server is named at the top, where Continue can't hide it.
            if request.destination == nil { LabeledContent("Goes to", value: "Wherever you choose") }
        }
    }
}

/// "Nov 22 to Dec 21, 2026". `end` is the midnight after the last day.
func dayRange(from start: Date, until end: Date, calendar: Calendar = .gregorianCurrent) -> String {
    let last = calendar.date(byAdding: .day, value: -1, to: end) ?? start
    let day = Date.FormatStyle.dateTime.day().month(.abbreviated)
    if calendar.isDate(start, inSameDayAs: last) { return last.formatted(day.year()) }
    let first = calendar.isDate(start, equalTo: last, toGranularity: .year)
        ? start.formatted(day) : start.formatted(day.year())
    return "\(first) to \(last.formatted(day.year()))"
}

/// Under the review and the outcome alike, while a file is made or sent.
private struct FileProgressBar: View {
    let requests: DataRequestModel

    private var title: String {
        if requests.sending { return "Sending your file" }
        guard let rows = requests.progress?.rowsWritten, rows > 0 else { return "Creating your file" }
        return "Creating your file: \(rows.formatted()) rows"
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ProgressView()
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).monospacedDigit()
                    Text("Keep PulsHealth open.").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            Button { requests.cancel() } label: { Text("Stop").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered)
                .controlSize(.large)
        }
        .linkBar()
    }
}

/// The file, once there is one, and what is left to do with it.
private struct FileRequestOutcome: View {
    @Environment(AppModel.self) private var model
    let request: DataRequest

    private var requests: DataRequestModel { model.dataRequests }
    private var isWhole: Bool {
        requests.result.map { $0.isComplete && $0.notRepresented.isEmpty && $0.warnings.isEmpty } ?? true
    }

    var body: some View {
        List {
            if requests.receipt != nil {
                RequestOutcomeHeader(
                    symbol: "checkmark.circle.fill", color: .green, title: "Sent, and finished",
                    detail: "\(request.destinationHost ?? "The server") confirmed it has your file.")
            } else if requests.handedOff {
                RequestOutcomeHeader(
                    symbol: "checkmark.circle.fill", color: .green, title: "File shared, and finished")
            } else if let problem = requests.error {
                RequestOutcomeHeader(
                    symbol: "exclamationmark.circle.fill", color: .orange, title: "Your file wasn’t confirmed",
                    detail: problem)
            } else {
                RequestOutcomeHeader(
                    symbol: isWhole ? "doc.zipper" : "exclamationmark.circle.fill",
                    color: isWhole ? .accentColor : .orange,
                    title: isWhole ? "Your file is ready" : "Your file is ready, with something missing")
            }
            if let receipt = requests.receipt {
                Section {
                    LabeledContent("Receipt") { Text(receipt.receipt).textSelection(.enabled) }
                }
            }
            if let result = requests.result, !isWhole {
                Section("Not in the file") {
                    ForEach(Missing.list(result)) { missing in
                        LabeledContent {
                        } label: {
                            Text(missing.name)
                            Text(missing.reason)
                        }
                    }
                }
            }
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .safeAreaInset(edge: .bottom) {
            if requests.isBusy { FileProgressBar(requests: requests) } else { actions }
        }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            if requests.result == nil {
                wide("Done") { requests.close() }.buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("dataRequest.done")
            } else {
                Group {
                    if request.destination == nil {
                        wide("Share File") { requests.showShare() }
                    } else {
                        wide(requests.error != nil ? "Try Again" : "Send What’s There") { requests.retrySend() }
                    }
                }
                .buttonStyle(.borderedProminent)
                wide("Delete File") { requests.discard(); requests.error = nil }.buttonStyle(.bordered)
            }
        }
        .controlSize(.large)
        .linkBar()
    }

    private func wide(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity) }
    }
}

/// One thing that was asked for and is not in the file.
private struct Missing: Identifiable {
    let id: Int
    let name: String
    let reason: String

    static func list(_ result: ExportResult) -> [Missing] {
        func name(_ type: String?) -> String {
            type.flatMap { HealthTypeCatalog.descriptor(for: $0)?.displayName } ?? "Some data"
        }
        var lines = (result.failures + result.warnings).map { (name($0.type), $0.message) }
        lines += result.notRepresented.keys.sorted { $0.rawValue < $1.rawValue }.map { dataset in
            let kind = dataset == .ecg ? "ECGs" : dataset == .heartbeatSeries ? "Heartbeat series" : dataset.rawValue
            return (kind, "A CSV file can’t hold these.")
        }
        lines += result.unmappableSamples.sorted { $0.key < $1.key }.map {
            (name($0.key), "\($0.value.formatted()) readings could not be converted.")
        }
        lines += result.limitedHistory.sorted { $0.key < $1.key }.map {
            (name($0.key), "Starts \($0.value.formatted(date: .abbreviated, time: .omitted)), the earliest iOS lets PulsHealth read.")
        }
        return lines.enumerated().map { Missing(id: $0.offset, name: $0.element.0, reason: $0.element.1) }
    }
}

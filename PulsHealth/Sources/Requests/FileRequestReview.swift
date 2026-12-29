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
                    Button("Cancel") { requests.close() }.disabled(requests.isBusy || requests.sharing || requests.mailing)
                }
            }
        }
        .interactiveDismissDisabled(requests.isBusy || requests.sharing || requests.mailing)
        .background(ActivitySheet(
            isPresented: Binding(get: { requests.sharing }, set: { if !$0 { requests.hideShare() } }),
            items: requests.result?.files ?? [], onFinish: { requests.shareFinished($0) }))
        .sheet(isPresented: Binding(get: { requests.mailing }, set: { if !$0 { requests.emailFinished(sent: false) } })) {
            if let request = requests.pending, let email = request.email, let files = requests.result?.files {
                RequestEmail(address: email, subject: request.emailSubject, files: files) { requests.emailFinished(sent: $0) }
                    .ignoresSafeArea()
            }
        }
    }

    // MARK: - What it asks for

    private func review(_ request: DataRequest) -> some View {
        List {
            Group {
                LinkHeader(
                    server: DataRequest.shownName(request.requester), title: String(localized: "Share a copy of your data?"), symbol: "person.fill",
                    purpose: DataRequest.given(request.purpose), destination: request.destinationHost ?? request.email,
                    destinationSymbol: request.email == nil ? "server.rack" : "envelope")
                RequestedDataSection(
                    items: request.types.map { RequestedItem(id: $0, type: $0, detail: request.detail(for: $0)) },
                    includes: requests.includes, set: { requests.set($0, included: $1) },
                    asksForRoutes: request.asksForRoutes)
                details(request)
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
                    title: request.destination == nil
                        ? String(localized: "Create File", comment: "Button") : String(localized: "Continue", comment: "Button"),
                    showDetails: { showsPrivacyDetails = true }
                ) {
                    requests.start(configuration: model.appliedConfig) { selection in
                        await model.requestHealthAccessForExport(selection: selection)
                    }
                }
            }
        }
    }

    private var waiting: String? {
        model.export.isRunning || model.exportBlockedByBackfill
            ? String(localized: "Wait for the export or sync that is running to finish.") : nil
    }

    @ViewBuilder private func details(_ request: DataRequest) -> some View {
        Section("How it works") {
            if let title = DataRequest.ownTitle(request.title, requester: request.requester) {
                LabeledContent("Request", value: title)
            }
            LabeledContent("How often", value: String(localized: "Once", comment: "How often data is sent"))
            if let range = try? request.bounds() {
                LabeledContent("Dates", value: dayRange(from: range.start, until: range.end))
                if let days = policy.historyDays, !policy.allowsExport(start: range.start) {
                    LabeledContent("Your plan", value: String(localized: "Free, last \(days) days", comment: "The Free plan, and how far back its data goes"))
                    NavigationLink("See PulsHealth Pro") { ProView(context: .dataRequestHistory) }
                }
            }
            // A server or an address is named at the top, where the button can't hide it.
            if request.destination == nil, request.email == nil {
                LabeledContent("Goes to", value: String(localized: "Wherever you choose", comment: "After “Goes to”: where a file is sent"))
            }
        }
    }
}

/// "Nov 22 to Dec 21, 2026". `end` is the midnight after the last day.
func dayRange(from start: Date, until end: Date, calendar: Calendar = .gregorianCurrent) -> String {
    let last = calendar.date(byAdding: .day, value: -1, to: end) ?? start
    let day = Date.FormatStyle.dateTime.day().month(.abbreviated)
    if calendar.isDate(start, inSameDayAs: last) { return last.shown(day.year()) }
    let first = calendar.isDate(start, equalTo: last, toGranularity: .year)
        ? start.shown(day) : start.shown(day.year())
    return String(localized: "\(first) to \(last.shown(day.year()))", comment: "A range of dates")
}

/// Under the review and the outcome alike, while a file is made or sent.
private struct FileProgressBar: View {
    let requests: DataRequestModel

    private var title: String {
        if requests.sending { return String(localized: "Sending your file") }
        guard let rows = requests.progress?.rowsWritten, rows > 0 else { return String(localized: "Creating your file") }
        return String(localized: "Creating your file: \(rows) rows", comment: "Rows of a table, written so far")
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
                    symbol: "checkmark.circle.fill", color: .green, title: String(localized: "Sent, and finished"),
                    detail: request.destinationHost.map {
                        String(localized: "\($0) confirmed it has your file.", comment: "%@ is the address of a server")
                    } ?? String(localized: "The server confirmed it has your file."))
            } else if requests.handedOff {
                RequestOutcomeHeader(
                    symbol: "checkmark.circle.fill", color: .green, title: String(localized: "File shared, and finished"))
            } else if let problem = requests.error {
                RequestOutcomeHeader(
                    symbol: "exclamationmark.circle.fill", color: .orange, title: String(localized: "Your file wasn’t confirmed"),
                    detail: problem)
            } else {
                RequestOutcomeHeader(
                    symbol: isWhole ? "doc.zipper" : "exclamationmark.circle.fill",
                    color: isWhole ? .accentColor : .orange,
                    title: isWhole
                        ? String(localized: "Your file is ready")
                        : String(localized: "Your file is ready, with something missing"),
                    detail: request.email.map { String(localized: "Send it to \($0).", comment: "%@ is an email address") })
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
                wide(String(localized: "Done", comment: "Button")) { requests.close() }.filledButtonStyle()
                    .accessibilityIdentifier("dataRequest.done")
            } else {
                Group {
                    if requests.canEmail {
                        wide(String(localized: "Email File", comment: "Button")) { requests.showEmail() }
                    } else if request.destination == nil {
                        wide(String(localized: "Share File", comment: "Button")) { requests.showShare() }
                    } else {
                        wide(requests.error != nil
                            ? String(localized: "Try Again", comment: "Button")
                            : String(localized: "Send What’s There", comment: "Button: sends the file although something is missing from it")
                        ) { requests.retrySend() }
                    }
                }
                .filledButtonStyle()
                if requests.canEmail {
                    wide(String(localized: "Share File", comment: "Button")) { requests.showShare() }.buttonStyle(.bordered)
                }
                wide(String(localized: "Delete File", comment: "Button")) { requests.discard(); requests.error = nil }.buttonStyle(.bordered)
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
            type.flatMap { HealthTypeCatalog.descriptor(for: $0)?.localizedName }
                ?? String(localized: "Some data", comment: "In place of the name of a kind of health data")
        }
        var lines = (result.failures + result.warnings).map { (name($0.type), $0.message) }
        lines += result.notRepresented.keys.sorted { $0.rawValue < $1.rawValue }.map { dataset in
            let kind = switch dataset {
            case .ecg: String(localized: "ECGs", comment: "Electrocardiograms")
            case .heartbeatSeries: String(localized: "Heartbeat series", comment: "A kind of health data")
            default: dataset.rawValue
            }
            return (kind, String(localized: "A CSV file can’t hold these.", comment: "Below a kind of data that is missing from the file"))
        }
        lines += result.unmappableSamples.sorted { $0.key < $1.key }.map {
            (name($0.key), String(localized: "\($0.value) readings could not be converted."))
        }
        lines += result.limitedHistory.sorted { $0.key < $1.key }.map {
            (name($0.key), String(
                localized: "Starts \($0.value.shown(date: .abbreviated, time: .omitted)), the earliest iOS lets PulsHealth read.",
                comment: "Below a kind of data. %@ is a date."))
        }
        return lines.enumerated().map { Missing(id: $0.offset, name: $0.element.0, reason: $0.element.1) }
    }
}

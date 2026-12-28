import SwiftUI
import PulsHealthSync

/// A one-time link: what it asks for and the dates, then the copy on its way,
/// then what the server confirmed. The facts are `OneTimeReview`'s; what
/// Continue does is `OneTimeModel.send`.
struct OneTimeLinkView: View {
    @Environment(AppModel.self) private var model
    /// What the sheet was opened with; what it keeps showing while it closes.
    let opened: OneTimeReview
    @State private var showsPrivacyDetails = false

    private var oneTime: OneTimeModel { model.oneTime }
    private var review: OneTimeReview { oneTime.review ?? opened }
    /// `send` asks for the current one again before it does anything.
    private var policy: SyncAccessPolicy { model.subscriptions.hasPro ? .unrestricted : .free }

    var body: some View {
        NavigationStack {
            Group {
                if case .sent(let result) = oneTime.phase {
                    SentCopyResult(
                        server: review.request.serverLabel, items: review.request.items.filter {
                            review.request.includes($0.id)
                        }, result: result,
                        retry: { oneTime.send(authorize: authorize) }, done: { oneTime.close() })
                } else {
                    request
                }
            }
            .navigationTitle(Text("Request", comment: "Noun: someone asks for data"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled(oneTime.isSending)
    }

    private func authorize(_ selection: ExportSelection) async {
        await model.requestHealthAccessForExport(selection: selection)
    }

    private var request: some View {
        List {
            Group {
                LinkHeader(server: review.request.serverLabel, title: review.title)
                LinkMessage(message: review.link.payload.message)
                LinkNotices(notices: review.notices)
                LinkDataSection(review: review.request, edit: oneTime.edit)
                detailsSection
            }
            .disabled(oneTime.isSending)
        }
        .contentMargins(.top, 0, for: .scrollContent)
        // The bar can end exactly where a row does, hiding that there is more.
        .scrollIndicatorsFlash(onAppear: true)
        .linkPrivacyDetails(isPresented: $showsPrivacyDetails, notes: review.privacyNotes)
        .toolbar {
            // While it sends, Stop in the bar is the way out.
            if !oneTime.isSending {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { oneTime.close() }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if case .sending(let count) = oneTime.phase {
                sendingBar(count)
            } else {
                LinkContinueBar(
                    problem: oneTime.problem, agreement: OneTimeReview.agreement, isBusy: false,
                    canContinue: review.canContinue(policy), identifier: "oneTimeLink",
                    showDetails: { showsPrivacyDetails = true }
                ) { oneTime.send(authorize: authorize) }
            }
        }
    }

    // MARK: - How often, and which days

    private var detailsSection: some View {
        Section {
            LabeledContent("How often", value: String(localized: "Once, nothing after that", comment: "How often data is sent"))
            if let dates = review.dates(policy) ?? review.requestedDates {
                LabeledContent("From") { day(dates.lowerBound) }
                LabeledContent("Through") { day(review.lastDay(of: dates)) }
            }
            // The plan matters only when it cuts the dates short.
            if let days = policy.historyDays, review.isShortened(policy) {
                LabeledContent("Your plan", value: String(localized: "Free, last \(days) days", comment: "The Free plan, and how far back its data goes"))
                NavigationLink("See PulsHealth Pro") { ProView(context: .oneTimeLinkHistory) }
            }
        } footer: {
            if let problem = review.datesProblem(policy) { Text(problem) }
        }
    }

    private func day(_ date: Date) -> Text {
        Text(date, format: .dateTime.day().month(.wide).year())
    }

    private func sendingBar(_ count: Int) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ProgressView()
                VStack(alignment: .leading, spacing: 2) {
                    Text(count == 0 ? "Sending your copy" : "Sent \(count) records so far")
                        .monospacedDigit()
                    Text("Keep PulsHealth open.").font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            Button { oneTime.stop() } label: { Text("Stop", comment: "Button: stops the sending").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered)
                .controlSize(.large)
        }
        .linkBar()
    }
}

/// What the server confirmed.
private struct SentCopyResult: View {
    let server: String
    /// What was asked of this copy, so a type with nothing in it is not hidden.
    let items: [SetupLinkReview.Item]
    let result: OneTimeSender.Result
    let retry: () -> Void
    let done: () -> Void

    private var isWhole: Bool { result.issues.isEmpty }

    private var sent: [SetupLinkReview.Item] { items.filter { result.counts[$0.id] != nil } }
    /// Types with nothing to send and no problem to report. HealthKit does not
    /// say whether that is no data or no access.
    private var empty: [SetupLinkReview.Item] {
        items.filter { item in
            result.counts[item.id] == nil && !result.issues.contains { $0.type == item.id }
        }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    Image(systemName: isWhole ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(isWhole ? Color.green : Color.orange)
                        .accessibilityHidden(true)
                    Text(isWhole ? "Sent, and finished" : "Sent, with something missing")
                        .font(.title2.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text(isWhole
                        ? String(
                            localized: "\(server) confirmed it has your copy. Nothing else will be sent.",
                            comment: "%@ is the address of a server")
                        : String(
                            localized: "\(server) confirmed what it received. Some of your data could not be read.",
                            comment: "%@ is the address of a server"))
                        .foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 20, leading: 4, bottom: 16, trailing: 4))
            }
            Section {
                ForEach(sent) { item in
                    LabeledContent {
                        Text(amount(item))
                    } label: {
                        Text(item.name)
                        if let date = result.limitedHistory[item.id] {
                            Text("Only from \(date.formatted(.dateTime.day().month(.wide)))", comment: "Below a kind of data that starts later than asked for. %@ is a date.")
                        }
                    }
                }
            } header: {
                Text("What was sent")
            }
            if !isWhole || !empty.isEmpty {
                Section("Not sent") {
                    ForEach(empty) { LabeledContent($0.name, value: String(localized: "No data or no access", comment: "Why a kind of data was not sent")) }
                    ForEach(result.issues.indices, id: \.self) { index in
                        let issue = result.issues[index]
                        LabeledContent {
                        } label: {
                            Text(issue.type.flatMap { HealthTypeCatalog.descriptor(for: $0)?.localizedName }
                                ?? String(localized: "Health data", comment: "In place of the name of a kind of health data"))
                            Text(issue.message)
                        }
                    }
                }
            }
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                Button(action: done) { Text("Done").frame(maxWidth: .infinity) }
                    .filledButtonStyle()
                    .accessibilityIdentifier("oneTimeLink.done")
                if !isWhole {
                    Button(action: retry) { Text("Try the rest again").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                }
            }
            .controlSize(.large)
            .linkBar()
        }
    }

    private func amount(_ item: SetupLinkReview.Item) -> String {
        guard let count = result.counts[item.id] else { return "" }
        func days(_ number: Int) -> String { String(localized: "\(number) days") }
        var parts: [String] = []
        if count.records > 0 {
            parts.append(
                item.id == HealthTypeCatalog.workoutIdentifier ? String(localized: "\(count.records) workouts")
                    : HealthTypeCatalog.isActivitySummary(item.id) ? days(count.records)
                    : String(localized: "\(count.records) readings", comment: "Recorded values of health data"))
        }
        if count.days > 0 { parts.append(days(count.days)) }
        if count.values > 0 {
            parts.append(String(localized: "\(count.values) values", comment: "Totals or averages, one for each hour or day"))
        }
        return parts.formatted(.list(type: .and, width: .narrow))
    }
}

/// One line of the person's own list of what they sent, on Connection history.
struct SentCopyRow: View {
    let copy: SentCopy
    let remove: () -> Void
    @State private var asksToRemove = false

    private var dates: String {
        let last = Calendar.gregorianCurrent.date(byAdding: .day, value: -1, to: copy.end) ?? copy.start
        let first = copy.start.formatted(date: .abbreviated, time: .omitted)
        return String(localized: "\(first) to \(last.formatted(date: .abbreviated, time: .omitted))", comment: "A range of dates")
    }
    private var types: String {
        copy.types.map {
            HealthTypeCatalog.descriptor(for: $0)?.localizedName
                ?? String(localized: "Other data", comment: "In place of the name of a kind of health data")
        }
            .sorted().formatted(.list(type: .and))
    }

    var body: some View {
        ConnectionSurface {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("One-time copy", systemImage: "doc.on.doc").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        Button("Remove from This List", systemImage: "trash", role: .destructive) { asksToRemove = true }
                    } label: {
                        Image(systemName: "ellipsis").foregroundStyle(.secondary)
                            .frame(minWidth: 44, minHeight: 28, alignment: .trailing).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Options")
                    .confirmationDialog(
                        "Remove from this list?", isPresented: $asksToRemove, titleVisibility: .visible
                    ) {
                        Button("Remove", role: .destructive, action: remove)
                    } message: {
                        Text("The copy stays on the server. Ask whoever sent you the link to delete it.")
                    }
                }
                Text(verbatim: copy.server).font(.system(.headline, design: .rounded))
                Text(copy.isComplete
                    ? String(
                        localized: "Sent \(copy.sentAt.formatted(date: .abbreviated, time: .shortened))",
                        comment: "One copy of the data was sent. %@ is a date and time.")
                    : String(
                        localized: "Sent in part \(copy.sentAt.formatted(date: .abbreviated, time: .shortened))",
                        comment: "Only part of the copy was sent. %@ is a date and time."))
                    .font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                Text(verbatim: "\(types)\n\(dates)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Shows the link over whatever is on screen, like `setupLinkReview` and
/// attached in the same two places for the same reason.
private struct OneTimeLinkModifier: ViewModifier {
    @Environment(AppModel.self) private var model
    let canPresent: Bool

    func body(content: Content) -> some View {
        content.sheet(item: Binding(
            get: { canPresent ? model.oneTime.review : nil },
            set: { if $0 == nil { model.oneTime.close() } }
        )) { review in
            OneTimeLinkView(opened: review).environment(model)
        }
    }
}

extension View {
    func oneTimeLink(canPresent: Bool) -> some View {
        modifier(OneTimeLinkModifier(canPresent: canPresent))
    }
}

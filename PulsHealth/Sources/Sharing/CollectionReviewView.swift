import SwiftUI
import PulsHealthSync

// What the review of an invitation says. Its data goes through PulsHealth, so
// unlike a link's, the wording says that PulsHealth stores it.
extension CollectionRequest {
    var isOnce: Bool { mode == "once" }
    /// Who asks, inside a sentence.
    var asker: String { DataRequest.given(organizer) ?? "whoever made this request" }

    var question: String {
        switch kind {
        case "study": "Share your data with this study?"
        case "group": "Share your data with this group?"
        default: isOnce ? "Share a copy of your data?" : "Share your data?"
        }
    }

    var agreement: String {
        SetupLinkReview.agreement(
            with: asker, DataRequest.given(organizer) == nil || kind == "general" ? "who" : "which")
    }

    var privacyNotes: [String] {
        var notes = [
            DataRequest.authorNote(name: organizer, contact: contact),
            "PulsHealth stores what you send, and \(asker) can download it."
                + (isOnce ? "" : " You can stop at any time."),
            "They see a code for you. Your name, email and the names of your apps and devices are not sent to them.",
            (hasOpenRetention
                ? "No time is set for keeping what you send. PulsHealth stores it until they delete it at your request, or either of you deletes their account."
                : "PulsHealth keeps each reading for \(retentionDays) days after it arrives.")
                + " Copies they download are theirs to keep or delete.",
        ]
        if metrics.contains(where: { $0.function != "raw" }) {
            notes.append(
                metrics.allSatisfy { $0.interval == nil }
                    ? "Daily numbers cover finished days only."
                    : "Aggregates cover finished hours, days, weeks or months only.")
        }
        return notes
    }

    /// Before withdrawing, which stops what is sent but deletes nothing.
    var withdrawalNote: String {
        "Nothing more is sent. "
            + (hasOpenRetention
                ? "What you already sent stays with PulsHealth until you request its deletion."
                : "PulsHealth deletes each reading \(retentionDays) days after it arrived.")
            + (DataRequest.given(contact) == nil
                ? " Copies they downloaded are theirs to keep or delete." : " Ask \(asker) about copies they downloaded.")
    }
}

/// When it runs and for how long PulsHealth keeps what arrives.
struct CollectionTermsRows: View {
    let request: CollectionRequest

    var body: some View {
        LabeledContent("How often", value: request.isOnce ? "Once" : "Keeps sending")
        LabeledContent("Dates", value: dates)
        LabeledContent(
            "Kept for", value: request.hasOpenRetention ? "Not specified, by PulsHealth" : "\(request.retentionDays) days, by PulsHealth")
    }

    private var dates: String {
        if let period = request.period {
            return period.text()
        }
        return request.isOnce ? "Last \(request.historyDays) days"
            : "Last \(request.historyDays) days, and the next \(request.durationDays)"
    }
}

/// An invitation to share through PulsHealth. Nothing is read or sent until
/// Continue, which is `SharingModel.join`.
struct CollectionReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let invitation: CollectionInvitation
    /// A test's request, in place of the service's.
    var preview: CollectionRequest?
    @State private var request: CollectionRequest?
    /// The needed ones, and any other the person turns on themselves.
    @State private var selected: Set<String> = []
    @State private var problem: String?
    @State private var showsPrivacyDetails = false
    @State private var signsIn = false

    /// `join` asks for the current one again before it does anything.
    private var policy: SyncAccessPolicy { model.subscriptions.hasPro ? .unrestricted : .free }

    var body: some View {
        List {
            if let request {
                LinkHeader(
                    server: request.organizer, title: request.question, symbol: "person.2.fill",
                    purpose: DataRequest.given(request.purpose))
                RequestedDataSection(
                    items: request.metrics.map {
                        RequestedItem(id: $0.id, type: $0.type, detail: $0.detail, isNeeded: $0.required)
                    },
                    includes: { selected.contains($0) },
                    set: { id, included in
                        if included { selected.insert(id) } else { selected.remove(id) }
                    })
                Section("How it works") {
                    if let title = DataRequest.ownTitle(request.title, requester: request.organizer) {
                        LabeledContent("Request", value: title)
                    }
                    CollectionTermsRows(request: request)
                    if let days = policy.historyDays, !request.allowsHistory(policy) {
                        LabeledContent("Your plan", value: "Free, last \(days) days")
                        NavigationLink("See PulsHealth Pro") { ProView(context: .dataRequestHistory) }
                    }
                }
                // Their words, not ours, and what Continue agrees to: the first
                // lines stay on the review however long the text is.
                Section("What you agree to") {
                    NavigationLink { AgreementTextView(request: request) } label: {
                        Text(request.consentText).lineLimit(4)
                    }
                    .accessibilityIdentifier("collection.consent")
                }
                if model.sharing.account.hasSession, model.sharing.account.problem != nil {
                    Section { NavigationLink("Check your account") { UserView(account: model.sharing.account) } }
                }
            } else if let problem {
                Section { Text(problem).foregroundStyle(.red) }
            } else {
                ProgressView("Loading request…")
            }
        }
        .contentMargins(.top, request == nil ? nil : 0, for: .scrollContent)
        .navigationTitle("Request").navigationBarTitleDisplayMode(.inline)
        .linkPrivacyDetails(isPresented: $showsPrivacyDetails, notes: request?.privacyNotes ?? [])
        .navigationDestination(isPresented: $signsIn) { UserView(account: model.sharing.account) }
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        .safeAreaInset(edge: .bottom) { if let request { bar(request) } }
        .task { await load() }
    }

    @ViewBuilder private func bar(_ request: CollectionRequest) -> some View {
        if let existing = model.sharing.enrollments.first(where: { $0.request.id == request.id }) {
            VStack(spacing: 10) {
                NavigationLink { SharingDetailView(enrollmentID: existing.id) } label: {
                    Text("Open Your Connection").frame(maxWidth: .infinity)
                }
                .filledButtonStyle()
                if model.sharing.hiddenConnections.contains(existing.id) {
                    Button { model.sharing.restoreConnection(existing.id) } label: {
                        Text("Show It in Connections Again").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .controlSize(.large)
            .linkBar()
        } else if model.sharing.account.hasSession {
            LinkContinueBar(
                problem: problem ?? model.sharing.problem, agreement: request.agreement, isBusy: model.sharing.busy,
                canContinue: !selected.isEmpty, identifier: "collection",
                showDetails: { showsPrivacyDetails = true }
            ) {
                Task {
                    await model.sharing.join(
                        request, metrics: request.metrics.filter { selected.contains($0.id) }, invite: invitation)
                }
            }
        } else {
            LinkContinueBar(
                problem: problem, agreement: nil, isBusy: false, canContinue: true, identifier: "collection.signIn",
                title: "Sign In to Continue", showDetails: { showsPrivacyDetails = true }
            ) { signsIn = true }
        }
    }

    private func load() async {
        do {
            let loaded: CollectionRequest?
            if let preview { loaded = preview }
            else { loaded = try await model.sharing.discover(invitation).first }
            guard let loaded else {
                throw CollectionError("This invitation has expired or was closed. Ask for a new link.")
            }
            // Coming back from signing in runs this again; keep what was chosen.
            if request == nil { selected = Set(loaded.metrics.filter(\.required).map(\.id)) }
            request = loaded; problem = nil
            await model.sharing.refresh()
        } catch { problem = error.localizedDescription }
    }
}

/// The organizer's own words, whole.
struct AgreementTextView: View {
    let request: CollectionRequest

    var body: some View {
        List {
            Section { Text(request.consentText).textSelection(.enabled) }
            if let contact = DataRequest.given(request.contact) {
                Section { LabeledContent("Contact", value: contact).textSelection(.enabled) }
            }
        }
        .navigationTitle("What you agree to").navigationBarTitleDisplayMode(.inline)
    }
}

#if DEBUG && targetEnvironment(simulator)
/// A made-up invitation, for the UI tests: a real one needs the service.
struct CollectionReviewFixtureView: View {
    @State private var model = AppModel()
    private let request: CollectionRequest

    /// `leavesOutTheRest` is one friend asking another: only the data is said.
    init(hasNoEnd: Bool, leavesOutTheRest: Bool = false) {
        let calendar = Calendar.gregorianCurrent, today = calendar.startOfDay(for: Date())
        let end = calendar.date(byAdding: .day, value: 90, to: today) ?? today
        func milliseconds(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970 * 1000) }
        var request = CollectionRequest(
            id: UUID(), title: "Request from Riverside Sleep Group", organizer: "Riverside Sleep Group", kind: "group",
            purpose: "To compare sleep before and after a change of shift.", contact: "sleep@riverside.example",
            consentText: "Who can see your data: the two people who run the group.", mode: "ongoing", historyDays: 30,
            durationDays: 90, retentionDays: 90,
            metrics: [
                CollectionMetric(type: "HKCategoryTypeIdentifierSleepAnalysis", function: "raw", required: true),
                CollectionMetric(type: "HKQuantityTypeIdentifierRestingHeartRate", function: "average", required: false),
                CollectionMetric(type: "HKQuantityTypeIdentifierRespiratoryRate", function: "average", required: false, interval: .month),
            ],
            version: 1, status: "open", listing: "private", startAt: milliseconds(today),
            endAt: hasNoEnd ? CollectionRequest.noEnd : milliseconds(end))
        if leavesOutTheRest {
            request.kind = "general"; request.organizer = DataRequest.noName
            request.title = DataRequest.title(from: request.organizer)
            request.purpose = DataRequest.notGiven; request.contact = DataRequest.notGiven
            request.consentText = CollectionRequest.consentText(purpose: nil)
            request.retentionDays = CollectionRequest.openRetention
        }
        self.request = request
    }

    var body: some View {
        NavigationStack { CollectionReviewView(invitation: CollectionInvitation(id: request.id), preview: request) }
            .environment(model)
    }
}
#endif

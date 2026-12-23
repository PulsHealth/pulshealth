import SwiftUI
import PulsHealthSync

/// Asking someone for their data, once or for as long as it is needed. Once
/// makes a request for a file, which is only a link: nothing is sent anywhere
/// to make it. Ongoing makes one that PulsHealth collects, which needs an
/// account. Both end at `RequestLinkView`.
struct AskForDataView: View {
    @Environment(AppModel.self) private var model
    @State private var draft = ConnectionDraft()
    @State private var file = FileConnectionDraft()
    @State private var loaded = false
    @State private var problem: String?
    /// Nothing is called missing before someone tries to go on without it.
    @State private var triedToCreate = false
    @State private var isBusy = false
    @State private var signsIn = false
    @State private var made: MadeRequest?
    /// Going back from the link leaves the form as it was, but not a draft.
    @State private var isDone = false

    private struct MadeRequest: Hashable {
        let link: URL
        let isOngoing: Bool
    }

    /// What has to be filled in before there can be a link. Who asks and why is
    /// not: it may be one friend asking another.
    private var missing: [String] {
        var fields: [String] = []
        if draft.metrics.isEmpty { fields.append("the data") }
        if !draft.isOngoing, file.sends, line(file.endpoint).isEmpty { fields.append("your server’s address") }
        return fields
    }

    /// The first type on the list that PulsHealth can't collect.
    private var onceOnly: String? {
        guard draft.isOngoing else { return nil }
        return draft.metrics.first { !RequestedTypesPicker.canCollect($0.type) }?.name
    }

    private var shownProblem: String? {
        if let onceOnly { return "\(onceOnly) can only be asked for once." }
        if triedToCreate, !missing.isEmpty { return "Still needed: \(missing.formatted(.list(type: .and)))." }
        if draft.isOngoing, model.sharing.serviceUnavailable { return "PulsHealth can’t take new requests right now." }
        return problem
    }

    var body: some View {
        Form {
            Section {
                Picker("How often", selection: $draft.mode) {
                    Text("Once").tag("once")
                    Text("Ongoing").tag("ongoing")
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section("What you need") {
                ForEach($draft.metrics) { RequestedMetricRow(metric: $0, isOngoing: draft.isOngoing) }
                    .onDelete { draft.metrics.remove(atOffsets: $0) }
                NavigationLink {
                    RequestedTypesPicker(metrics: $draft.metrics, isOngoing: draft.isOngoing)
                } label: {
                    Text(draft.metrics.isEmpty ? "Choose data" : "Add or remove data").foregroundStyle(Color.accentColor)
                }
                .accessibilityIdentifier("askForData.types")
            }
            if draft.isOngoing { howLong } else { whichDays }
            Section("What they will see") {
                RequestField(title: "Your name or group", text: $draft.organizer)
                RequestField(title: "What it’s for", text: $draft.purpose)
                RequestField(title: "Email or link to reach you", text: $draft.contact)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                if draft.isOngoing { RequestField(title: "Who can see their data", text: $draft.consent) }
            }
            Section("Where it goes") {
                if draft.isOngoing { collection } else { delivery }
            }
            if draft.isOngoing, model.sharing.account.hasSession, model.sharing.account.problem != nil {
                Section { NavigationLink("Check your account") { UserView(account: model.sharing.account) } }
            }
        }
        .contentMargins(.top, 12, for: .scrollContent)
        .navigationTitle("Ask for data").navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            LinkContinueBar(
                problem: shownProblem, agreement: nil, isBusy: isBusy, canContinue: onceOnly == nil,
                identifier: "askForData", title: "Create Link", action: create)
        }
        .onAppear { if !loaded { load(); loaded = true } }
        // What was typed waits here until there is a link, or it is emptied.
        .onDisappear { if !isDone { save() } }
        .onChange(of: draft.mode) { problem = nil; triedToCreate = false }
        .onChange(of: model.sharing.accountRevision) { if made?.isOngoing == true { made = nil } }
        .task(id: draft.isOngoing) { if draft.isOngoing { await model.sharing.account.restore() } }
        .navigationDestination(item: $made) { RequestLinkView(link: $0.link, isOngoing: $0.isOngoing) }
        .navigationDestination(isPresented: $signsIn) { UserView(account: model.sharing.account) }
    }

    private var whichDays: some View {
        Section("Which days") {
            DatePicker("From", selection: $file.start, in: ...file.end, displayedComponents: .date)
            DatePicker("Through", selection: $file.end, in: ...Date(), displayedComponents: .date)
        }
    }

    private var howLong: some View {
        Section("How long") {
            DatePicker("Starts", selection: $draft.startDate, displayedComponents: .date)
            Picker("Ends", selection: Binding(get: { draft.hasNoEnd ?? false }, set: { draft.hasNoEnd = $0 })) {
                Text("On a date").tag(false)
                Text("No end date").tag(true)
            }
            .accessibilityIdentifier("askForData.ends")
            if draft.hasNoEnd != true {
                DatePicker(
                    "End date", selection: $draft.endDate, in: max(draft.startDate, Date())...,
                    displayedComponents: .date)
            }
        }
    }

    @ViewBuilder private var delivery: some View {
        Picker("Sent to", selection: $file.sends) {
            Text("They choose").tag(false)
            Text("My server").tag(true)
        }
        if file.sends {
            TextField("https://", text: $file.endpoint)
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                .accessibilityLabel("Address on your server")
            Link("What the server needs", destination: URL(string: "https://pulshealth.com/docs/requests/")!)
        }
        Picker("File", selection: $file.format) {
            Text("CSV").tag(ExportFormat.csv)
            Text("JSON").tag(ExportFormat.json)
            Text("JSONL").tag(ExportFormat.jsonl)
        }
    }

    @ViewBuilder private var collection: some View {
        LabeledContent("Sent to", value: "PulsHealth server")
        Picker("Kept for", selection: $draft.retention) {
            // A draft may hold a number that is not on the menu. No set time is
            // the highest, so it comes last.
            ForEach(Set([7, 30, 90, 180, 365, CollectionRequest.openRetention, draft.retention]).sorted(), id: \.self) {
                Text($0 == CollectionRequest.openRetention ? "Not specified" : "\($0) days").tag($0)
            }
        }
        .accessibilityIdentifier("askForData.keptFor")
    }

    private func load() {
        draft = model.sharing.creationDraft
        file = draft.file ?? FileConnectionDraft()
    }

    private func save() {
        draft.file = file
        model.sharing.creationDraft = draft
        do { try model.sharing.saveDraft() } catch { problem = error.localizedDescription }
    }

    private func create() {
        triedToCreate = true
        guard missing.isEmpty else { return }
        guard draft.isOngoing else { return createFileRequest() }
        guard model.sharing.account.hasSession else { signsIn = true; return }
        Task { await createCollection() }
    }

    /// What was typed, on one line, or the words for a field left empty.
    private func line(_ text: String, or missing: String = "") -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return line.isEmpty ? missing : line
    }

    private func createFileRequest() {
        do {
            let name = line(draft.organizer, or: DataRequest.noName)
            let request = DataRequest(
                title: DataRequest.title(from: name), requester: name,
                purpose: line(draft.purpose, or: DataRequest.notGiven),
                contact: line(draft.contact, or: DataRequest.notGiven), startDay: DataRequest.day(file.start), endDay: DataRequest.day(file.end),
                metrics: draft.metrics.map { .init(type: $0.type, function: AggregateFunction(rawValue: $0.function)) },
                format: file.format, destination: try file.destination())
            made = MadeRequest(link: try request.link(), isOngoing: false)
            isDone = true; problem = nil
            try model.sharing.clearDraft()
        } catch { problem = error.localizedDescription }
    }

    private struct Definition: Encodable {
        var title, organizer, kind, purpose, contact, consentText, mode: String
        var historyDays, durationDays, retentionDays: Int
        var metrics: [CollectionMetric]
        var startAt, endAt: Int64
    }
    private struct Create: Encodable { var action = "create"; var definition: Definition; var listed = false }

    private func createCollection() async {
        isBusy = true
        defer { isBusy = false }
        do {
            var asked = draft
            asked.organizer = line(draft.organizer); asked.purpose = line(draft.purpose)
            asked.contact = line(draft.contact); asked.consent = line(draft.consent)
            let period = try asked.period()
            // The service wants the two day counts even though the dates decide.
            let name = line(asked.organizer, or: DataRequest.noName)
            let definition = Definition(
                title: DataRequest.title(from: name), organizer: name, kind: "general",
                purpose: line(asked.purpose, or: DataRequest.notGiven),
                contact: line(asked.contact, or: DataRequest.notGiven), consentText: asked.consentText, mode: "ongoing",
                historyDays: 30, durationDays: 90, retentionDays: asked.retention, metrics: asked.metrics,
                startAt: period.startAt, endAt: period.endAt)
            let response: CollectionResponse<CollectionRequest> =
                try await model.sharing.command(Create(definition: definition))
            guard let code = response.invite, let link = CollectionInvitation.link(id: response.result.id, code: code)
            else {
                throw CollectionError(
                    "The request was created, but its link didn’t arrive. Open it in Connections to make a new one.")
            }
            made = MadeRequest(link: link, isOngoing: true)
            isDone = true; problem = nil
            try model.sharing.clearDraft()
            await model.sharing.refresh()
        } catch { problem = error.localizedDescription }
    }
}

/// A field that still says what it is once it is filled in.
struct RequestField: View {
    let title: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(title, text: $text, prompt: Text("Optional"))
                // The prompt replaces the title, so VoiceOver would hear only that.
                .accessibilityLabel(title)
        }
    }
}

/// One type and how much of it. Opens a page when there is a choice to make.
private struct RequestedMetricRow: View {
    @Binding var metric: CollectionMetric
    let isOngoing: Bool

    var body: some View {
        if metric.functions.isEmpty, !isOngoing {
            row
        } else {
            NavigationLink {
                RequestedMetricView(metric: $metric, isOngoing: isOngoing)
            } label: { row }
        }
    }

    @ViewBuilder private var row: some View {
        if let descriptor = HealthTypeCatalog.descriptor(for: metric.type) {
            LinkDataRow(
                icon: TypeIcon(descriptor), name: metric.name,
                detail: isOngoing && !metric.required ? "\(metric.choice), optional" : metric.choice)
        }
    }
}

private struct RequestedMetricView: View {
    @Binding var metric: CollectionMetric
    let isOngoing: Bool

    var body: some View {
        Form {
            Section { RequestedAmountPicker(metric: $metric) }
            if isOngoing { Section { Toggle("Needed to join", isOn: $metric.required) } }
        }
        .navigationTitle(metric.name).navigationBarTitleDisplayMode(.inline)
    }
}

/// The same picker as a server's and an export's. A request takes a type one
/// way only, so its menu is a choice of one.
private struct RequestedTypesPicker: View {
    @Binding var metrics: [CollectionMetric]
    let isOngoing: Bool

    /// The most either kind of request can hold.
    private static let limit = 30
    /// Set when something was left out because the request is full.
    @State private var isFull = false

    /// PulsHealth's own storage takes quantities and categories.
    static func canCollect(_ type: String) -> Bool {
        HealthTypeCatalog.descriptor(for: type).map { [.quantity, .category].contains($0.kind) } ?? false
    }

    private var types: [HealthTypeDescriptor] {
        HealthTypeCatalog.all.filter { !isOngoing || Self.canCollect($0.identifier) || isChosen($0.identifier) }
    }

    private func isChosen(_ type: String) -> Bool { metrics.contains { $0.type == type } }

    private func metric(_ type: String) -> CollectionMetric? { metrics.first { $0.type == type } }

    private func choose(_ types: [String], _ chosen: Bool) {
        guard chosen else { return metrics.removeAll { types.contains($0.type) } }
        let new = types.filter { !isChosen($0) }
        let room = max(0, Self.limit - metrics.count)
        metrics += new.prefix(room).map { CollectionMetric(type: $0, function: usual($0)) }
        isFull = new.count > room
    }

    var body: some View {
        DataPicker(
            title: "Choose data",
            types: types,
            isChosen: isChosen,
            choose: choose,
            summary: { metric($0)?.choice },
            isLocked: { _ in metrics.count >= Self.limit },
            unlock: { isFull = true },
            // A request is one list, so each type says how much is asked for.
            trailing: { type in
                if let index = metrics.firstIndex(where: { $0.type == type.identifier }), !metrics[index].functions.isEmpty {
                    Menu { RequestedAmountPicker(metric: $metrics[index]) } label: {
                        PickerRowSymbol(name: "chevron.up.chevron.down")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("How much of \(type.displayName)")
                }
            },
            extras: { _ in EmptyView() },
            choices: {
                Button("Common Set", systemImage: "star") {
                    choose(types.map(\.identifier).filter(TypePresets.common.contains), true)
                }
                Button("None", systemImage: "xmark.circle", role: .destructive) { metrics = [] }
                    .disabled(metrics.isEmpty)
            })
        .alert("A request can ask for up to \(Self.limit) types", isPresented: $isFull) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Remove one to choose another.")
        }
    }

    /// A day's total for what adds up over a day, every reading for the rest.
    private func usual(_ type: String) -> AggregateFunction? {
        HealthTypeCatalog.allowedAggregateFunctions(for: type).contains(.sum) ? .sum : nil
    }
}

private struct RequestedAmountPicker: View {
    @Binding var metric: CollectionMetric

    /// The unit follows from the choice, so both change together.
    private var function: Binding<AggregateFunction?> {
        Binding(
            get: { AggregateFunction(rawValue: metric.function) },
            set: {
                let isRequired = metric.required
                metric = CollectionMetric(type: metric.type, function: $0)
                metric.required = isRequired
            })
    }

    var body: some View {
        Picker("How much", selection: function) {
            Text(CollectionMetric.choice(metric.type, nil)).tag(AggregateFunction?.none)
            ForEach(metric.functions) {
                Text(CollectionMetric.choice(metric.type, $0)).tag(AggregateFunction?.some($0))
            }
        }
        .pickerStyle(.inline).labelsHidden()
    }
}

/// What whoever asks picks from, in the words of every other picker. The
/// person answering reads `detail`, which needs no knowledge of the app.
private extension CollectionMetric {
    var choice: String { Self.choice(type, AggregateFunction(rawValue: function)) }

    static func choice(_ type: String, _ function: AggregateFunction?) -> String {
        guard let function else { return "Raw Samples" }
        return AggregateConfig(
            typeIdentifier: type, function: function, intervalValue: 1, intervalUnit: .day, deviceFilter: .all).label
    }

    /// A draft may hold one the menu no longer offers.
    var functions: [AggregateFunction] {
        let choices = AggregateFunction.choices(for: type)
        return choices + [AggregateFunction(rawValue: function)].compactMap { $0 }.filter { !choices.contains($0) }
    }
}

/// The request, ready to hand over.
struct RequestLinkView: View {
    @Environment(AppModel.self) private var model
    let link: URL
    /// Ongoing requests are kept by the account, so this one exists already.
    let isOngoing: Bool
    private var qr: UIImage? { RequestQRCode.image(for: link) }
    /// A link that opens only in the app says where to get it. A web address
    /// has a page that does.
    private var message: Text? {
        link.scheme == "puls" ? Text("Open this with PulsHealth: https://apps.apple.com/app/id6757657354") : nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Text("Your request is ready").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                if let qr {
                    // The image has its own quiet zone.
                    Image(uiImage: qr).interpolation(.none).resizable().scaledToFit()
                        .frame(maxWidth: 340).clipShape(RoundedRectangle(cornerRadius: 24))
                        .accessibilityLabel("PulsHealth request QR code")
                }
            }
            .frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.top, 20)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        // Going back would only offer to create it twice.
        .navigationBarBackButtonHidden(isOngoing)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Done") { model.sharing.returnToConnections = UUID() }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                ShareLink(item: link, message: message) { Text("Share Link").frame(maxWidth: .infinity) }
                .filledButtonStyle()
                .accessibilityIdentifier("requestLink.share")
                if let qr {
                    ShareLink(
                        item: Image(uiImage: qr), preview: SharePreview("PulsHealth request", image: Image(uiImage: qr))
                    ) { Text("Share QR Code").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                }
            }
            .controlSize(.large)
            .linkBar()
        }
    }
}

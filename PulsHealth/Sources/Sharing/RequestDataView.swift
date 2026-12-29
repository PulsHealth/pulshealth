import SwiftUI
import PulsHealthSync

/// Asking someone for their data, from Settings and from Share with someone: as it comes or one copy, which,
/// to where, and what they see. It ends in a link, reviewed on the other iPhone
/// like any other (`SetupLinkReviewView`, `CollectionReviewView`).
struct RequestDataView: View {
    @Environment(AppModel.self) private var model
    /// Closes this page and the link's.
    let done: () -> Void
    @State private var problem: String?
    @State private var isBusy = false
    @State private var signsIn = false
    @State private var link: URL?

    private var draft: RequestDraft { model.sharing.requestDraft }

    private var destination: RequestDraft.Destination? { model.requestDestination }

    private var server: ServerModel? {
        guard case .server(let id) = destination else { return nil }
        return model.connections.first { $0.id == id }
    }

    /// Why the destination can't take what was chosen, or the days can't hold it.
    private var misfit: String? {
        if let problem = draft.daysProblem { return problem }
        return switch destination {
        case .pulsHealth: draft.pulsHealthProblem
        case .file, .email, .upload: draft.fileProblem
        case .server, nil: nil
        }
    }

    private var canCreate: Bool {
        !draft.selection.typeIdentifiers.isEmpty && destination != nil && misfit == nil
    }

    var body: some View {
        @Bindable var sharing = model.sharing
        Form {
            Section {
                Picker("How often", selection: $sharing.requestDraft.isOnce) {
                    Text("Sync", comment: "How often: data keeps coming").tag(false)
                    Text("One time", comment: "How often: one copy, nothing after it").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section("Data") {
                NavigationLink { RawSamplesPicker(scope: .request) } label: {
                    ChosenDataRow(title: String(localized: "Raw Samples"), names: names(draft.raw), symbol: "waveform.path.ecg", color: .red)
                }
                .accessibilityIdentifier("requestData.raw")
                NavigationLink { AggregatesPicker(scope: .request) } label: {
                    ChosenDataRow(
                        title: String(localized: "Aggregates"), names: names(AggregateList(draft.aggregates).typeIdentifiers), note: aggregatesNote, symbol: "chart.bar.fill",
                        color: .orange)
                }
                .accessibilityIdentifier("requestData.aggregates")
            }
            if draft.isOnce {
                Section("Days") {
                    DatePicker(
                        String(localized: "From", comment: "Before a date, the first day"), selection: $sharing.requestDraft.firstDay, in: ...draft.lastDay,
                        displayedComponents: .date)
                    DatePicker(
                        String(localized: "Through", comment: "Before a date, the last day, which is included"), selection: $sharing.requestDraft.lastDay, in: draft.firstDay...Date(),
                        displayedComponents: .date)
                }
            }
            Section("Destination") {
                NavigationLink { RequestDestinationView() } label: {
                    destinationRow
                }
                .accessibilityIdentifier("requestData.destination")
                if let host = server?.localHost {
                    Label("\(host) works only on your home network.", systemImage: "wifi").font(.subheadline)
                }
                if let destination, destination.isFile { fileRows(destination) }
            }
            if let destination, destination.isFile {
                ExportFormatSection(
                    format: $sharing.requestDraft.format, options: $sharing.requestDraft.csvOptions,
                    zipped: destination == .upload ? nil : $sharing.requestDraft.zipped)
            }
            Section("What they see") {
                RequestField(title: String(localized: "Your name"), text: $sharing.requestDraft.name)
                    .textContentType(.name)
                RequestField(title: String(localized: "Message"), text: $sharing.requestDraft.message, axis: .vertical)
            }
        }
        .disabled(isBusy)
        .contentMargins(.top, 12, for: .scrollContent)
        .navigationTitle("Request data").navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            LinkContinueBar(
                problem: misfit ?? problem, agreement: nil, isBusy: isBusy, canContinue: canCreate,
                identifier: "requestData", title: String(localized: "Create Link", comment: "Button")
            ) { Task { await create() } }
        }
        .onChange(of: draft) { problem = nil }
        .task { await model.askWhichServersTakeRequests() }
        .navigationDestination(item: $link) { RequestLinkView(link: $0, done: done) }
        .navigationDestination(isPresented: $signsIn) { UserView(account: model.sharing.account) }
    }

    @ViewBuilder private var destinationRow: some View {
        switch destination {
        case .file: RequestDestinationRow.file
        case .email: RequestDestinationRow.email
        case .upload: RequestDestinationRow.upload
        case .pulsHealth: RequestDestinationRow.pulsHealth
        case .server:
            if let server {
                RequestDestinationRow(title: server.name, detail: server.address == server.name ? nil : server.address)
            }
        case nil:
            HStack {
                Text("Server")
                Spacer()
                Text("Choose", comment: "Nothing is chosen yet").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func fileRows(_ destination: RequestDraft.Destination) -> some View {
        @Bindable var sharing = model.sharing
        if destination == .email {
            RequestField(
                title: String(localized: "Email"), text: $sharing.requestDraft.email, prompt: Text(verbatim: "name@example.com"))
                .textContentType(.emailAddress).keyboardType(.emailAddress)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
        }
        if destination == .upload {
            TextField(String("https://"), text: $sharing.requestDraft.endpoint)
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                .accessibilityLabel("Address that takes the file")
            Link("What the address needs", destination: URL(string: "https://pulshealth.com/docs/requests/")!)
        }
    }

    private func names(_ types: Set<String>) -> [String] {
        HealthTypeCatalog.all.filter { types.contains($0.identifier) }.map(\.localizedName)
    }

    /// "one total a day", or how many there are when they differ too much to say.
    private var aggregatesNote: String? {
        let chosen = draft.aggregates
        var amounts: [String] = []
        for amount in chosen.map(\.amount) where !amounts.contains(amount) { amounts.append(amount) }
        if amounts.count < 2 { return amounts.first }
        if amounts.count == 2, Set(chosen.map(\.typeIdentifier)).count == 1 { return amounts.joinedByAnd }
        return chosen.allSatisfy(\.isDailyDefault)
            ? String(localized: "one value a day", comment: "How much is asked for, after a list of data types and a comma")
            : String(localized: "\(chosen.count) aggregates", comment: "How much is asked for, after a list of data types and a comma")
    }

    private func create() async {
        problem = nil
        isBusy = true
        defer { isBusy = false }
        if destination == .pulsHealth, !model.sharing.account.hasSession {
            await model.sharing.account.restore()
            guard model.sharing.account.hasSession else { signsIn = true; return }
        }
        do {
            switch destination {
            case .file, .email, .upload: link = try destination.map(draft.fileLink)
            case .pulsHealth: link = try await model.sharing.requestLink(for: draft)
            case .server: link = try await server?.requestLink(for: draft)
            case nil: break
            }
            if link != nil { model.sharing.requestDraft = RequestDraft() }
        } catch {
            problem = error.localizedDescription
        }
    }
}

extension AppModel {
    /// The person's own servers. One that someone else's link set up is theirs,
    /// and PulsHealth's has a row of its own.
    var requestServers: [ServerModel] {
        connections.filter { !$0.appliedConfig.isSetUpByLink && !$0.usesPulsHealthDatabase }
    }

    /// Where the request on screen goes: what was chosen, if it still can. Or
    /// else wherever the other person sends one copy, and data that keeps coming
    /// to the first of the person's servers that can take it.
    var requestDestination: RequestDraft.Destination? {
        let draft = sharing.requestDraft
        switch draft.destination {
        case .some(let choice) where choice.isFile && draft.isOnce: return choice
        case .pulsHealth where !draft.isOnce: return .pulsHealth
        case .server(let id) where requestServers.contains { $0.id == id && $0.canInvite }: return .server(id)
        default: break
        }
        // One copy needs no server: they send the file however they like.
        if draft.isOnce { return .file }
        return requestServers.first(where: \.canInvite).map { .server($0.id) }
    }

    /// Whether a server can is known from its last connection, and may have
    /// changed since: it was updated, or could not be reached.
    func askWhichServersTakeRequests() async {
        for server in requestServers where !server.canInvite { await server.refreshServerCapabilities() }
    }
}

private struct RequestDestinationRow: View {
    let title: String
    let detail: String?
    var symbol = "server.rack"
    var isChosen = false

    static var pulsHealth: Self { Self(title: String(localized: "PulsHealth server"), detail: PulsHealthDatabase.viewerURL.host()) }
    static var file: Self {
        Self(
            title: String(localized: "They choose", comment: "Where the file is sent: the other person decides"),
            detail: String(localized: "AirDrop, Messages, email and more", comment: "Ways the other person can send a file"),
            symbol: "square.and.arrow.up")
    }
    static var email: Self {
        Self(title: String(localized: "Your email", comment: "Where the file is sent"), detail: nil, symbol: "envelope.fill")
    }
    static var upload: Self { Self(title: String(localized: "A web address"), detail: nil, symbol: "globe") }

    var body: some View {
        HStack(spacing: 14) {
            TypeIcon(symbol: symbol, color: .blue, size: .small)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).foregroundStyle(Color.primary)
                if let detail { Text(verbatim: detail).font(.subheadline).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
            if isChosen {
                Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint).accessibilityHidden(true)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

private struct RequestDestinationView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if model.sharing.requestDraft.isOnce {
                Section {
                    row(.file, .file)
                    row(.email, .email)
                    row(.upload, .upload)
                }
            }
            Section {
                ForEach(model.requestServers) { server in
                    let problem = server.requestProblem
                    row(.server(server.id), RequestDestinationRow(
                        title: server.name,
                        detail: problem ?? (server.address == server.name ? nil : server.address)))
                    .disabled(problem != nil)
                }
                // PulsHealth's own server collects for as long as it goes on.
                if !model.sharing.requestDraft.isOnce { row(.pulsHealth, .pulsHealth) }
                // The same page as Add a connection. The server is in this list
                // once it is connected. Opened directly, like this page itself: a
                // route would go into the Connections tab's path, below it.
                NavigationLink { ServerSettingsView(scanOnArrival: false, preferred: .own) } label: {
                    TileRow(title: String(localized: "Another server"), symbol: "plus", color: .gray)
                }
            }
        }
        .navigationTitle("Destination").navigationBarTitleDisplayMode(.inline)
        .task { await model.askWhichServersTakeRequests() }
    }

    private func row(_ destination: RequestDraft.Destination, _ row: RequestDestinationRow) -> some View {
        let isChosen = model.requestDestination == destination
        var row = row
        row.isChosen = isChosen
        return Button {
            model.sharing.requestDraft.destination = destination
            dismiss()
        } label: { row }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// A field that still says what it is once it is filled in.
struct RequestField: View {
    let title: String
    @Binding var text: String
    var axis: Axis = .horizontal
    var prompt = Text("Optional")

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(title, text: $text, prompt: prompt, axis: axis)
                // The prompt replaces the title, so VoiceOver would hear only that.
                .accessibilityLabel(title)
        }
    }
}

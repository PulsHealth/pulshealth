import SwiftUI
import PulsHealthSync

/// Asking someone for their data, from Settings: as it comes or one copy, which,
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

    /// Why the destination can't take what was chosen.
    private var misfit: String? {
        switch destination {
        case .pulsHealth: draft.pulsHealthProblem
        case .file: draft.fileProblem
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
                    Text("Sync").tag(false)
                    Text("One time").tag(true)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            Section("Data") {
                NavigationLink { RequestedRawPicker() } label: {
                    ChosenDataRow(title: "Raw Samples", names: names(draft.raw), symbol: "waveform.path.ecg", color: .red)
                }
                .accessibilityIdentifier("requestData.raw")
                NavigationLink { RequestedDailyPicker() } label: {
                    ChosenDataRow(
                        title: "Aggregates", names: names(draft.daily), note: dailyNote, symbol: "chart.bar.fill",
                        color: .orange)
                }
                .accessibilityIdentifier("requestData.aggregates")
            }
            if draft.isOnce {
                Section("Days") {
                    DatePicker(
                        "From", selection: $sharing.requestDraft.firstDay, in: ...draft.lastDay,
                        displayedComponents: .date)
                    DatePicker(
                        "Through", selection: $sharing.requestDraft.lastDay, in: draft.firstDay...Date(),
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
                if destination == .file { fileRows }
            }
            Section("What they see") {
                RequestField(title: "Your name", text: $sharing.requestDraft.name)
                    .textContentType(.name)
                RequestField(title: "Message", text: $sharing.requestDraft.message, axis: .vertical)
            }
        }
        .disabled(isBusy)
        .contentMargins(.top, 12, for: .scrollContent)
        .navigationTitle("Request data").navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            LinkContinueBar(
                problem: misfit ?? problem, agreement: nil, isBusy: isBusy, canContinue: canCreate,
                identifier: "requestData", title: "Create Link"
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
        case .pulsHealth: RequestDestinationRow.pulsHealth
        case .server:
            if let server {
                RequestDestinationRow(title: server.name, detail: server.address == server.name ? nil : server.address)
            }
        case nil:
            HStack {
                Text("Server")
                Spacer()
                Text("Choose").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var fileRows: some View {
        @Bindable var sharing = model.sharing
        Picker("Format", selection: $sharing.requestDraft.format) {
            Text("CSV").tag(ExportFormat.csv)
            Text("JSON").tag(ExportFormat.json)
            Text("JSONL").tag(ExportFormat.jsonl)
        }
        Picker("Sent to", selection: $sharing.requestDraft.uploads) {
            Text("They choose").tag(false)
            Text("A web address").tag(true)
        }
        if draft.uploads {
            TextField("https://", text: $sharing.requestDraft.endpoint)
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                .accessibilityLabel("Address that takes the file")
            Link("What the address needs", destination: URL(string: "https://pulshealth.com/docs/requests/")!)
        }
    }

    private func names(_ types: Set<String>) -> [String] {
        HealthTypeCatalog.all.filter { types.contains($0.identifier) }.map(\.displayName)
    }

    /// "one total a day", when that is what every one of them is.
    private var dailyNote: String? {
        let functions = Set(draft.daily.compactMap { AggregateConfig.dailyDefault(for: $0)?.function })
        guard let only = functions.first else { return nil }
        return functions.count == 1 ? "one \(only.plainName.lowercased()) a day" : "one value a day"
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
            case .file: link = try draft.fileLink()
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

    /// Where the request on screen goes: what was chosen, if it still can, or
    /// else the first of the person's servers that can.
    var requestDestination: RequestDraft.Destination? {
        let draft = sharing.requestDraft
        switch draft.destination {
        case .file where draft.isOnce: return .file
        case .pulsHealth where !draft.isOnce: return .pulsHealth
        case .server(let id) where requestServers.contains { $0.id == id && $0.canInvite }: return .server(id)
        default: break
        }
        if let server = requestServers.first(where: \.canInvite) { return .server(server.id) }
        return draft.isOnce ? .file : nil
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

    static let pulsHealth = Self(title: "PulsHealth server", detail: PulsHealthDatabase.viewerURL.host())
    static let file = Self(title: "A file", detail: nil, symbol: "doc.fill")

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
            Section {
                ForEach(model.requestServers) { server in
                    let problem = server.requestProblem
                    row(.server(server.id), RequestDestinationRow(
                        title: server.name,
                        detail: problem ?? (server.address == server.name ? nil : server.address)))
                    .disabled(problem != nil)
                }
                // PulsHealth's own server collects for as long as it goes on.
                if model.sharing.requestDraft.isOnce { row(.file, .file) } else { row(.pulsHealth, .pulsHealth) }
                // The same page as Add a connection. The server is in this list
                // once it is connected.
                NavigationLink(value: SyncRoute.server(scan: false, choice: .own)) {
                    TileRow(title: "Another server", symbol: "plus", color: .gray)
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

/// The same pickers as a server's. A request's Aggregates are each type's daily
/// value, the one a link can ask for.
private struct RequestedRawPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var sharing = model.sharing
        RequestedPicker(title: "Raw Samples", types: HealthTypeCatalog.all, chosen: $sharing.requestDraft.raw) { type in
            // A file has each workout without these.
            if type.identifier == HealthTypeCatalog.workoutIdentifier, model.requestDestination != .file {
                Toggle("Route", isOn: $sharing.requestDraft.includesRoutes)
                Toggle("Heart rate, speed and laps", isOn: $sharing.requestDraft.includesEnhancedWorkouts)
            }
        }
    }
}

private struct RequestedDailyPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var sharing = model.sharing
        RequestedPicker(
            title: "Aggregates", types: AggregateList.measurementTypes, chosen: $sharing.requestDraft.daily,
            summary: { AggregateConfig.dailyDefault(for: $0)?.label }
        ) { _ in EmptyView() }
    }
}

private struct RequestedPicker<Extras: View>: View {
    let title: String
    let types: [HealthTypeDescriptor]
    @Binding var chosen: Set<String>
    var summary: (String) -> String? = { _ in nil }
    @ViewBuilder let extras: (HealthTypeDescriptor) -> Extras

    var body: some View {
        let all = Set(types.map(\.identifier))
        DataPicker(
            title: title,
            types: types,
            isChosen: { chosen.contains($0) },
            choose: { types, isOn in
                if isOn { chosen.formUnion(types) } else { chosen.subtract(types) }
            },
            summary: summary,
            trailing: { _ in EmptyView() },
            extras: extras,
            choices: {
                Button("Common Set", systemImage: "star") { chosen.formUnion(TypePresets.common.intersection(all)) }
                Button("All Types", systemImage: "checkmark.circle") { chosen = all }
                Button("None", systemImage: "xmark.circle", role: .destructive) { chosen = [] }
                    .disabled(chosen.isEmpty)
            })
    }
}

/// A field that still says what it is once it is filled in.
struct RequestField: View {
    let title: String
    @Binding var text: String
    var axis: Axis = .horizontal

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(title, text: $text, prompt: Text("Optional"), axis: axis)
                // The prompt replaces the title, so VoiceOver would hear only that.
                .accessibilityLabel(title)
        }
    }
}

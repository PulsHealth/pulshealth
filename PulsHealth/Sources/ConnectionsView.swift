import SwiftUI
import PulsHealthSync

struct ConnectionsView: View {
    @Environment(AppModel.self) private var model
    @Binding var path: [SyncRoute]
    @State private var history = false
    init(path: Binding<[SyncRoute]>, history: Bool = false) {
        _path = path; _history = State(initialValue: history)
    }
    private var enrollments: [CollectionEnrollment] {
        model.sharing.enrollments.filter { e in
            !model.sharing.hiddenConnections.contains(e.id) &&
            (history == (["stopped", "complete"].contains(e.status) || e.end < Date() && e.request.mode == "ongoing"))
        }
    }
    private var memberships: [MemberRecord] { model.memberships.connections.filter { $0.isOver == history } }
    var body: some View {
        ConnectionPage {
            if model.stateFileUnreadable { ConnectionNotice(title: "Settings unavailable", message: StateUnreadableNotice.message) }
            if !history {
                if model.sharing.hasSavedDraft {
                    NavigationLink(value: SyncRoute.createRequest) {
                        ConnectionRow(title: "Finish request setup", ownership: "Draft", detail: model.sharing.creationDraft.name, status: "Not created", symbol: "square.and.pencil")
                    }
                }
                // Its page shows the server on screen, so opening one selects it.
                ForEach(model.servers.filter { $0.isConnected || $0.isSettingUpInitialSync }) { server in
                    Button {
                        model.select(server)
                        path.append(.personal)
                    } label: {
                        TimelineView(.everyMinute) { _ in
                            ConnectionRow(
                                title: server.name, ownership: server.sharesWithSomeone ? "Shared with" : "Personal",
                                detail: server.connectionDetail, status: server.connectionStatus, symbol: "externaldrive")
                        }
                    }
                }
                ForEach(model.sharing.requests.filter { $0.status == "open" }) { request in
                    NavigationLink(value: SyncRoute.organizer(request.id)) { organizerRow(request) }
                }
            } else {
                ForEach(model.sharing.requests.filter { $0.status != "open" }) { request in
                    NavigationLink(value: SyncRoute.organizer(request.id)) { organizerRow(request) }
                }
                ForEach(model.oneTime.copies) { copy in
                    SentCopyRow(copy: copy) { model.oneTime.removeCopy(copy.id) }
                }
            }
            ForEach(memberships) { record in
                NavigationLink(value: SyncRoute.member(record.id)) {
                    ConnectionRow(
                        title: record.business, ownership: "Shared with",
                        detail: record.lastSent.map { "Last sent \($0.ago)" } ?? "Nothing sent yet",
                        status: record.status(
                            isSyncing: model.memberships.syncing.contains(record.id),
                            policy: model.subscriptions.hasPro ? .unrestricted : .free),
                        symbol: "person.2")
                }
            }
            ForEach(enrollments.filter { e in !model.sharing.requests.contains { $0.id == e.request.id } }) { enrollment in
                NavigationLink(value: SyncRoute.contribution(enrollment.id)) {
                    let status = ConnectionPresentation.sharing(enrollment, running: model.sharing.running.contains(enrollment.id), enabled: model.sharing.isEnabled(enrollment.id))
                    ConnectionRow(title: enrollment.request.title, ownership: DataRequest.given(enrollment.request.organizer).map { "Managed by \($0)" } ?? DataRequest.noName,
                                  detail: enrollment.lastReceived.map { "Last receipt \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "\(enrollment.metrics.count) metrics · \(enrollment.request.mode == "once" ? "One time" : "Ongoing")",
                                  status: status.label, symbol: status.symbol)
                }
            }
            if let problem = model.sharing.connectionListProblem {
                ConnectionSurface {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Sharing unavailable", systemImage: "exclamationmark.circle").font(.headline)
                        Text(problem).font(.subheadline).foregroundStyle(.secondary)
                        HStack {
                            Button("Try Again") { Task { await model.sharing.refresh() } }
                            NavigationLink("Account", value: SyncRoute.account)
                        }.buttonStyle(.bordered)
                    }
                }
            }
            if !history && !model.servers.contains(where: { $0.isConnected || $0.isSettingUpInitialSync }) && model.sharing.requests.isEmpty && enrollments.isEmpty && memberships.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "server.rack").font(.system(size: 38, weight: .light)).foregroundStyle(.tint)
                        .frame(width: 76, height: 76).background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 24))
                    Text("Where should your data go?").font(.title2.bold()).multilineTextAlignment(.center)
                    Text("Connect a server, or share with someone.").foregroundStyle(.secondary).multilineTextAlignment(.center)
                    NavigationLink("Add a connection", value: SyncRoute.addConnection).filledButtonStyle().controlSize(.large)
                }.frame(maxWidth: .infinity).padding(.vertical, 48)
            }
            // Quiet, and only once there is something behind it.
            if !history && (!model.oneTime.copies.isEmpty || model.memberships.connections.contains(where: \.isOver)) {
                NavigationLink(value: SyncRoute.history) {
                    Text("Connection history").font(.subheadline).foregroundStyle(Color.accentColor)
                        .frame(maxWidth: .infinity).padding(.vertical, 10).contentShape(Rectangle())
                }
            }
            if history && enrollments.isEmpty && memberships.isEmpty && model.oneTime.copies.isEmpty && !model.sharing.requests.contains(where: { $0.status != "open" }) {
                ContentUnavailableView("No past connections", systemImage: "clock.arrow.circlepath",
                                       description: Text("Completed and expired connections, and copies you sent once, will appear here."))
            }
        }
        .buttonStyle(.plain)
        .navigationTitle(history ? "Connection history" : "Connections")
        .toolbar { if !history { ToolbarItem(placement: .primaryAction) { NavigationLink(value: SyncRoute.addConnection) { Image(systemName: "plus").foregroundStyle(Color.accentColor) }.accessibilityLabel("Add a connection") } } }
        .task { await model.sharing.refresh() }
        .refreshable { await model.sharing.refresh() }
    }
    private func organizerRow(_ r: CollectionRequest) -> some View {
        ConnectionRow(title: r.title, ownership: "You organize · \(r.participantCount ?? 0) participants",
                      detail: r.lastContribution.map { "Last contribution \(Date(timeIntervalSince1970: Double($0)/1000).formatted(date: .abbreviated, time: .shortened))" } ?? "No contributions yet",
                      status: r.status == "closed" ? "Closed" : (r.participantCount ?? 0) == 0 ? "Awaiting participants" : "Open", symbol: "person.2")
    }
}
private extension ServerModel {
    /// Set up by someone else's link. On screen it is theirs, like a business.
    var sharesWithSomeone: Bool { (isConnected ? appliedConfig : config).isSetUpByLink }

    /// The address, unless the name is it already, and the last sync.
    var connectionDetail: String {
        let receipt = lastSync.map { "Last sync \($0.ago)" } ?? "Nothing sent yet"
        return [address == name ? nil : address, receipt].compactMap(\.self).joined(separator: " · ")
    }

    var connectionStatus: String {
        if !isConnected { return "Finish setup" }
        if isPaused { return "Paused" }
        if syncPausedByPlan { return "Paused by plan" }
        if backfillActive || isSyncingAll { return "Syncing" }
        if isRefused { return "No longer accepted" }
        if typesFailed > 0 { return "Needs attention" }
        return lastSync == nil ? "Active" : "Synced"
    }
}

/// Quiet cards match the Connections mockups without List's row chrome.
struct ConnectionPage<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14, content: content)
                .frame(maxWidth: 620).frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 28)
        }.background(Color(uiColor: .systemGroupedBackground))
    }
}
struct ConnectionSurface<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        content().frame(maxWidth: .infinity, alignment: .leading).padding(18)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(uiColor: .separator).opacity(0.16), lineWidth: 1))
    }
}
struct ConnectionNotice: View {
    var title: String
    var message: String
    var body: some View { ConnectionSurface { VStack(alignment: .leading, spacing: 8) { Text(title).font(.headline); Text(message).font(.subheadline).foregroundStyle(.secondary) } } }
}
struct ConnectionRow: View {
    var title: String
    var ownership: String
    var detail: String
    var status: String
    var symbol: String
    private var statusColor: Color {
        if status == "Syncing" { return .blue }
        if ["Paused", "Needs attention", "Paused by plan", "Check Health access", "Finish setup", "No longer accepted"].contains(status) { return .orange }
        if ["Open", "Awaiting participants"].contains(status) { return .purple }
        if ["Synced", "Active"].contains(status) { return .green }
        return .secondary
    }
    var body: some View {
        ConnectionSurface {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: ownership.hasPrefix("Personal") ? "externaldrive" : "person.2").accessibilityHidden(true)
                    Text(ownership)
                }
                .font(.caption).foregroundStyle(.secondary)
                HStack(alignment: .top, spacing: 14) {
                    Text(title).font(.system(.headline, design: .rounded)).foregroundStyle(.primary)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).padding(.top, 3)
                }
                HStack(spacing: 6) {
                    if status == "Syncing" { ProgressView().controlSize(.mini).tint(statusColor) }
                    else { Circle().fill(statusColor).frame(width: 6, height: 6) }
                    Text(status).font(.subheadline.weight(.medium)).foregroundStyle(statusColor)
                }
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }.contentShape(RoundedRectangle(cornerRadius: 20))
    }
}
struct ConnectionChoice: View {
    var title: String
    var detail: String? = nil
    var symbol: String
    var body: some View {
        ConnectionSurface {
            HStack(spacing: 15) {
                Image(systemName: symbol).font(.system(size: 23, weight: .regular)).foregroundStyle(.tint)
                    .frame(width: 48, height: 48).background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }.contentShape(RoundedRectangle(cornerRadius: 20))
    }
}
struct AddConnectionView: View {
    var body: some View {
        ConnectionPage {
            NavigationLink(value: SyncRoute.server(scan: false, choice: .own)) { ConnectionChoice(title: "Your server", symbol: "server.rack") }.accessibilityLabel("Your server")
            NavigationLink(value: SyncRoute.managedDatabase) { ConnectionChoice(title: "PulsHealth server", symbol: "cloud") }.accessibilityLabel("PulsHealth server")
            NavigationLink(value: SyncRoute.share) { ConnectionChoice(title: "Share with someone", symbol: "person.2") }.accessibilityLabel("Share with someone")
        }.buttonStyle(.plain).navigationTitle("Add a connection")
    }
}
/// Sharing starts with a code or link from the other person. Either row takes
/// every kind of PulsHealth code, because people cannot tell which they have.
struct ShareWithSomeoneView: View {
    @Environment(AppModel.self) private var model
    @State private var scanning = false
    @State private var problem: String?
    var body: some View {
        ConnectionPage {
            Button { scanning = true } label: { ConnectionChoice(title: "Scan a code", symbol: "qrcode.viewfinder") }.accessibilityLabel("Scan a code")
            NavigationLink(value: SyncRoute.pasteLink) { ConnectionChoice(title: "Paste a link", symbol: "link") }.accessibilityLabel("Paste a link")
            if let problem { Text(problem).font(.subheadline).foregroundStyle(.red) }
            NavigationLink("Ask someone for their data", value: SyncRoute.createRequest)
                .foregroundStyle(.tint).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.plain)
        .navigationTitle("Share with someone")
        .codeScanner(isPresented: $scanning) { code in
            do { try model.open(code); problem = nil }
            catch { problem = error.localizedDescription }
        }
    }
}

/// Register exactly once at the Connections stack root, never on a pushed page.
struct ConnectionRouteView: View {
    @Environment(AppModel.self) private var model
    var route: SyncRoute
    @Binding var path: [SyncRoute]
    var body: some View {
        switch route {
        case .personal: SyncView(path: $path)
        case .account: UserView(account: model.sharing.account)
        case .addConnection: AddConnectionView()
        case .ownDatabase: ServerSettingsView(scanOnArrival: false, preferred: .own)
        case .connectionSettings: ConnectionSettingsView()
        case .managedDatabase: PulsHealthConnectionSetupView()
        case .share: ShareWithSomeoneView()
        case .pasteLink: PasteLinkView()
        case .createRequest: AskForDataView()
        case .history: ConnectionsView(path: $path, history: true)
        case .organizer(let id): OrganizerConnectionView(requestID: id)
        case .contribution(let id): SharingDetailView(enrollmentID: id)
        case .participants(let id): CollectionParticipantsView(requestID: id)
        case .member(let id): MemberConnectionView(id: id)
        case .deletion(let id):
            if let enrollment = model.sharing.enrollments.first(where: { $0.id == id }) { ConnectionDeletionView(enrollment: enrollment) }
        case .server(let scan, let choice): ServerSettingsView(scanOnArrival: scan, preferred: choice)
        case .person(let id): InvitedPersonView(userID: id)
        case .rawSamples: RawSamplesPicker(scope: .sync)
        case .aggregates: AggregatesPicker(scope: .sync)
        case .activity: ActivityView()
        case .type(let id): if let status = model.statuses.first(where: { $0.id == id }) { TypeDetailView(status: status) }
        case .aggregateType(let id): if let descriptor = HealthTypeCatalog.descriptor(for: id) { AggregateTypeView(descriptor: descriptor, scope: .sync) }
        }
    }
}

/// Settings belong to the server on screen; adding another starts at +.
struct ConnectionSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var loaded = false

    var body: some View {
        let server = model.server
        Form {
            Section("Name (optional)") {
                TextField(server.automaticName, text: $name)
                    .accessibilityIdentifier("connection.name")
            }
            Section("Server") {
                Text(server.address ?? "").textSelection(.enabled)
                DisclosureGroup("Account details") {
                    LabeledContent("User ID", value: server.appliedConfig.userID)
                        .font(.caption).textSelection(.enabled)
                }
                NavigationLink("Edit connection details", value: SyncRoute.server(scan: false))
                NavigationLink("Sync settings") { ConnectionSyncSettingsView() }
            }
            if let error = model.lastErrorMessage { Section { Text(error).foregroundStyle(.red) } }
        }
        .navigationTitle("Connection settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") {
                    Task { if await server.rename(name) { dismiss() } }
                }.disabled(server.isUpdatingConnection || !server.isConnected)
            }
        }
        .onAppear {
            if !loaded { name = server.destination?.name ?? ""; loaded = true }
        }
    }
}

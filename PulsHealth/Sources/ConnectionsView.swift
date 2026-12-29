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
    private var sharedWith: String {
        String(localized: "Shared with", comment: "Small label above a name: the data is shared with that business or person")
    }
    private func detail(of enrollment: CollectionEnrollment) -> String {
        if let received = enrollment.lastReceived {
            return String(localized: "Last received \(received.shown(date: .abbreviated, time: .shortened))", comment: "%@ is a date and time")
        }
        let metrics = String(localized: "\(enrollment.metrics.count) metrics", comment: "Kinds of health data that are shared")
        let mode = enrollment.request.mode == "once"
            ? String(localized: "One time", comment: "The data is shared once")
            : String(localized: "Ongoing", comment: "The data is shared again and again")
        return "\(metrics) · \(mode)"
    }
    var body: some View {
        ConnectionPage {
            if model.stateFileUnreadable { ConnectionNotice(title: String(localized: "Settings unavailable"), message: StateUnreadableNotice.message) }
            if !history {
                // Its page shows the server on screen, so opening one selects it.
                ForEach(model.servers.filter { $0.isConnected || $0.isSettingUpInitialSync }) { server in
                    Button {
                        model.select(server)
                        path.append(.personal)
                    } label: {
                        TimelineView(.everyMinute) { _ in
                            ConnectionRow(
                                title: server.name, ownership: server.sharesWithSomeone ? sharedWith : String(localized: "Personal", comment: "Small label above a server's name: it is the person's own"), isPersonal: !server.sharesWithSomeone,
                                detail: server.connectionDetail, status: server.connectionStatus, symbol: "externaldrive")
                        }
                    }
                }
            } else {
                ForEach(model.oneTime.copies) { copy in
                    SentCopyRow(copy: copy) { model.oneTime.removeCopy(copy.id) }
                }
            }
            ForEach(memberships) { record in
                NavigationLink(value: SyncRoute.member(record.id)) {
                    ConnectionRow(
                        title: record.business, ownership: sharedWith,
                        detail: record.lastSent.map { String(localized: "Last sent \($0.ago)", comment: "%@ is how long ago, such as: 4 min. ago") } ?? String(localized: "Nothing sent yet"),
                        status: record.status(
                            isSyncing: model.memberships.syncing.contains(record.id),
                            policy: model.subscriptions.hasPro ? .unrestricted : .free),
                        symbol: "person.2")
                }
            }
            ForEach(enrollments) { enrollment in
                NavigationLink(value: SyncRoute.contribution(enrollment.id)) {
                    let status = ConnectionPresentation.sharing(enrollment, running: model.sharing.running.contains(enrollment.id), enabled: model.sharing.isEnabled(enrollment.id))
                    ConnectionRow(title: enrollment.request.shownTitle, ownership: DataRequest.given(enrollment.request.organizer).map { String(localized: "Managed by \($0)", comment: "%@ is the name of a person or organization") } ?? DataRequest.shownName(DataRequest.noName),
                                  detail: detail(of: enrollment),
                                  status: status.status, symbol: status.symbol)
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
            if !history && !model.servers.contains(where: { $0.isConnected || $0.isSettingUpInitialSync }) && enrollments.isEmpty && memberships.isEmpty {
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
            if history && enrollments.isEmpty && memberships.isEmpty && model.oneTime.copies.isEmpty {
                ContentUnavailableView("No past connections", systemImage: "clock.arrow.circlepath",
                                       description: Text("Completed and expired connections, and copies you sent once, will appear here."))
            }
        }
        .buttonStyle(.plain)
        .wrappingTitle(history ? String(localized: "Connection history") : String(localized: "Connections"))
        .toolbar { if !history { ToolbarItem(placement: .primaryAction) { NavigationLink(value: SyncRoute.addConnection) { Image(systemName: "plus").foregroundStyle(Color.accentColor) }.accessibilityLabel("Add a connection") } } }
        .task { await model.sharing.refresh() }
        .refreshable { await model.sharing.refresh() }
    }
}
private extension ServerModel {
    /// Set up by someone else's link. On screen it is theirs, like a business.
    var sharesWithSomeone: Bool { (isConnected ? appliedConfig : config).isSetUpByLink }

    /// The address, unless the name is it already, and the last sync.
    var connectionDetail: String {
        let receipt = lastSync.map { String(localized: "Last sync \($0.ago)", comment: "%@ is how long ago, such as: 4 min. ago") }
            ?? String(localized: "Nothing sent yet")
        return [address == name ? nil : address, receipt].compactMap(\.self).joined(separator: " · ")
    }

    var connectionStatus: ConnectionStatus {
        if !isConnected { return .finishSetup }
        if isPaused { return .paused }
        if syncPausedByPlan { return .pausedByPlan }
        if backfillActive || isSyncingAll { return .syncing }
        if isRefused { return .refused }
        if typesFailed > 0 { return .needsAttention }
        return lastSync == nil ? .active : .synced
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
    /// On a server of the person's own, not shared with anyone.
    var isPersonal = false
    var detail: String
    var status: ConnectionStatus
    var symbol: String
    private var statusColor: Color {
        switch status.tone {
        case .busy: .blue
        case .attention: .orange
        case .good: .green
        case .quiet: .secondary
        }
    }
    var body: some View {
        ConnectionSurface {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: isPersonal ? "externaldrive" : "person.2").accessibilityHidden(true)
                    Text(ownership)
                }
                .font(.caption).foregroundStyle(.secondary)
                HStack(alignment: .top, spacing: 14) {
                    Text(title).font(.system(.headline, design: .rounded)).foregroundStyle(.primary)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).padding(.top, 3)
                }
                HStack(spacing: 6) {
                    if status == .syncing { ProgressView().controlSize(.mini).tint(statusColor) }
                    else { Circle().fill(statusColor).frame(width: 6, height: 6) }
                    Text(status.label).font(.subheadline.weight(.medium)).foregroundStyle(statusColor)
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
                Image(systemName: "chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }.contentShape(RoundedRectangle(cornerRadius: 20))
    }
}
struct AddConnectionView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var body: some View {
        ConnectionPage {
            NavigationLink(value: SyncRoute.server(scan: false, choice: .own)) { ConnectionChoice(title: String(localized: "Your server"), symbol: "server.rack") }.accessibilityLabel("Your server")
            NavigationLink(value: SyncRoute.managedDatabase) { ConnectionChoice(title: String(localized: "PulsHealth server"), symbol: "cloud") }.accessibilityLabel("PulsHealth server")
            NavigationLink(value: SyncRoute.share) { ConnectionChoice(title: String(localized: "Share with someone"), symbol: "person.2") }.accessibilityLabel("Share with someone")
        }.buttonStyle(.plain).wrappingTitle(String(localized: "Add a connection"))
            // A large title is cut off, not wrapped, at the largest text sizes.
            .navigationBarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .automatic)
    }
}
/// Sharing starts with a code or link from the other person. Either row takes
/// every kind of PulsHealth code, because people cannot tell which they have.
struct ShareWithSomeoneView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Leads to the Export tab, where a file for someone is made.
    @Environment(TypeActions.self) private var actions: TypeActions?
    @State private var scanning = false
    @State private var problem: String?
    var body: some View {
        ConnectionPage {
            Button { scanning = true } label: { ConnectionChoice(title: String(localized: "Scan a code"), symbol: "qrcode.viewfinder") }.accessibilityLabel("Scan a code")
            NavigationLink(value: SyncRoute.pasteLink) { ConnectionChoice(title: String(localized: "Paste a link"), symbol: "link") }.accessibilityLabel("Paste a link")
            Button { actions?.destination = .export } label: { ConnectionChoice(title: String(localized: "Send a file"), symbol: "doc") }.accessibilityLabel("Send a file")
            if let problem { Text(problem).font(.subheadline).foregroundStyle(.red) }
            NavigationLink("Ask someone for their data", value: SyncRoute.requestData)
                .foregroundStyle(.tint).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.plain)
        .wrappingTitle(String(localized: "Share with someone"))
        .navigationBarTitleDisplayMode(dynamicTypeSize.isAccessibilitySize ? .inline : .automatic)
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
        // The page Settings opens too, never a second one.
        case .requestData: RequestDataView { path.removeAll { $0 == .requestData } }
        case .history: ConnectionsView(path: $path, history: true)
        case .contribution(let id): SharingDetailView(enrollmentID: id)
        case .member(let id): MemberConnectionView(id: id)
        case .deletion(let id):
            if let enrollment = model.sharing.enrollments.first(where: { $0.id == id }) { ConnectionDeletionView(enrollment: enrollment) }
        case .server(let scan, let choice): ServerSettingsView(scanOnArrival: scan, preferred: choice)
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

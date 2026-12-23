import SwiftUI
import PulsHealthSync

/// Screens the Connections tab pushes. A server's own (`personal`, its settings,
/// pickers, types and activity) show the one on screen, `AppModel.server`.
/// Value-based so `RootView`, which owns the
/// stack's path, can pop back to the Database screen when a pairing link is
/// accepted while another of them is on top.
enum SyncRoute: Hashable {
    case personal, account
    case addConnection, ownDatabase, share, pasteLink, createRequest, history, managedDatabase
    case connectionSettings
    case organizer(UUID), contribution(UUID), participants(UUID), deletion(UUID)
    case member(UUID)
    /// Someone invited to send to the server on screen, by their user ID.
    case person(String)
    /// The Database screen; `scan` opens the pairing scanner on arrival, and
    /// `choice` is the option picked on the first-time screen (`SyncIntro`).
    case server(scan: Bool, choice: DatabaseDestination? = nil)
    /// The Raw Samples and Aggregates pickers (each section's Edit).
    case rawSamples
    case aggregates
    case activity
    /// A type's raw sync details.
    case type(String)
    /// A type's aggregates.
    case aggregateType(String)
}

/// Shown while this launch could not read the stored settings
/// (`AppModel.stateFileUnreadable`): what is on screen is an empty stand-in,
/// nothing is lost, and a relaunch loads the real thing.
struct StateUnreadableNotice: View {
    static let message = "PulsHealth started before this iPhone was unlocked and couldn’t read its settings, so none are shown and nothing can be saved. Nothing is lost: close PulsHealth from the app switcher and open it again."

    var body: some View {
        CardSection("Settings not loaded", subtitle: Self.message) {
            Image(systemName: "lock.fill")
                .font(.title3)
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
        } content: {
            EmptyView()
        }
    }
}

/// One server's page: where the data goes and how that is going. With no server
/// applied it is the first-time screen (`SyncIntro`): what syncing does and
/// the two places it can go — a supported way to use the app, not a fault;
/// the first tap on Sync is where the database is asked for, never the
/// first-run flow. With one it is the status of the sync, what is sent —
/// Raw Samples and Aggregates, each with Edit for its picker — and the way to
/// the Database and Activity screens.
struct SyncView: View {
    /// The stack's path, owned by `RootView` (a pairing link pushes onto it
    /// from outside); the first-time screen pushes the Database screen
    /// through it so its choices can be buttons rather than list rows, and
    /// the sections' Edit buttons push their pickers the same way.
    @Binding var path: [SyncRoute]
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var serverToRemove: ServerModel?
    @State private var isChangingPause = false
    @State private var isInviting = false
    @State private var showsAllRaw = false
    @State private var showsAllAggregates = false

    /// Rows a section shows before Show All.
    private static let collapsedRows = 5

    var body: some View {
        List {
            if model.stateFileUnreadable {
                StateUnreadableNotice()
            }
            // Keyed on the *applied* server — where data goes today — so a URL
            // half-typed on the Database screen does not hide it.
            if model.appliedConfig.serverURL == nil && !model.isSettingUpInitialSync {
                SyncIntro { path.append(.server(scan: false, choice: $0)) }
            } else if model.isSettingUpInitialSync {
                initialSyncSection
                rawSamplesSection
                aggregatesSection
            } else {
                statusSection
                peopleSection
                limitedHistoryNotice
                rawSamplesSection
                aggregatesSection
            }
            linksSection
            if model.server.isConnected {
                Section {
                    // The one in the status card is out of sight from here.
                    if model.server.isPaused {
                        Button("Resume") { changePause { await $0.resume() } }.disabled(isChangingPause)
                    } else {
                        Button("Pause") { changePause { await $0.pause() } }.disabled(isChangingPause)
                    }
                    Button("Remove Connection", role: .destructive) { serverToRemove = model.server }
                }
            }
        }
        .navigationTitle(connectionTitle)
        .fullScreenCover(item: $serverToRemove) { server in
            ConnectionRemovalView(server: server) {
                let removed = await model.removeConnection(server)
                if removed { model.sharing.returnToConnections = UUID() }
                return removed
            }
        }
        .refreshable {
            async let people: Void = model.server.refreshInvitations()
            await model.syncNow(trigger: "pull-to-refresh")
            await people
        }
        .task(id: model.server.canInvite) { await model.server.refreshInvitations() }
        .sheet(isPresented: $isInviting) { InviteView(server: model.server) }
        .alert(
            "Error",
            isPresented: Binding(
                get: { model.lastErrorMessage != nil && serverToRemove == nil },
                set: { if !$0 { model.lastErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.lastErrorMessage ?? "")
        }
    }

    /// Who else sends to this server, on a server the person runs.
    @ViewBuilder private var peopleSection: some View {
        if model.server.canInvite {
            Section("People") {
                ForEach(model.server.invitations) { person in
                    NavigationLink(value: SyncRoute.person(person.userID)) {
                        TimelineView(.everyMinute) { _ in InvitedPersonRow(person: person) }
                    }
                }
                actionRow("Invite someone", symbol: "person.badge.plus") { isInviting = true }
                    .accessibilityIdentifier("people.invite")
            }
        }
    }

    private var connectionTitle: String {
        if model.isSettingUpInitialSync { return "Review connection" }
        return model.server.isConnected ? model.server.name : "Connect server"
    }

    private func changePause(_ change: @escaping (ServerModel) async -> Void) {
        let server = model.server
        isChangingPause = true
        Task {
            await change(server)
            isChangingPause = false
        }
    }

    /// First connection is staged on the normal Sync screen. The existing
    /// pickers and Apply bar are shared with later edits; no setup-only page.
    private var initialSyncSection: some View {
        CardSection("Ready for your first sync", subtitle: "Review your types and history, then tap Apply to start.") {
            Image(systemName: "checklist").foregroundStyle(.tint)
        } content: {
            LabeledContent("Server", value: DatabaseSetup.databaseLabel(model.config.serverURL) ?? "Server")
            DatePicker("Sync data from", selection: Binding {
                model.subscriptions.hasPro ? model.config.startDate
                    : max(model.config.startDate, SyncAccessPolicy.free.earliestDate() ?? model.config.startDate)
            } set: { model.setSyncStartDate($0) }, in: ...Date(), displayedComponents: .date)
                .accessibilityIdentifier("initialSync.startDate")
            if !model.subscriptions.hasPro {
                Text("Free sync includes 5 types and the most recent 30 days. Pro unlocks more types and earlier history.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Status

    /// How the sync is going, what this server has got, and the one thing to
    /// do about it, in one card.
    private var statusSection: some View {
        Section {
            // So that "Synced just now" does not stay on a screen left open.
            TimelineView(.everyMinute) { _ in statusRow(syncStatus) }
                .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            // Bottom, for a label that wraps at a large text size.
            HStack(alignment: .bottom, spacing: 16) {
                StatTile(label: "Samples sent", value: model.totalSamples.compactString)
                Divider()
                StatTile(label: "Uploaded", value: model.totalBytes.byteString)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            if model.server.isPaused {
                actionRow("Resume", symbol: "play.fill") { changePause { await $0.resume() } }
                    .disabled(isChangingPause)
            } else if model.syncPausedByPlan {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { planLimitActions }
                    VStack(alignment: .leading, spacing: 12) { planLimitActions }
                }
                .padding(.vertical, 4)
            } else {
                actionRow("Sync Now", symbol: "arrow.triangle.2.circlepath") {
                    Task { await model.syncNow(trigger: "manual") }
                }
                .disabled(model.backfillActive || !model.configured)
            }
        }
    }

    private func statusRow(_ status: SyncStatus) -> some View {
        HStack(spacing: 12) {
            if let symbol = status.symbol {
                TypeIcon(symbol: symbol, color: status.color)
            } else {
                ProgressView().frame(width: TypeIcon.Size.regular.side, height: TypeIcon.Size.regular.side)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(status.title).font(.headline)
                if let detail = status.detail {
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                if let address {
                    Text(verbatim: address).font(.subheadline).foregroundStyle(.secondary)
                }
                if let message = status.message {
                    Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
                if !model.server.isPaused, !model.syncPausedByPlan, !model.server.isRefused, let pausedSummary {
                    Text(pausedSummary).font(.caption).foregroundStyle(.orange)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func actionRow(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { rowLabel(title, symbol: symbol) }
    }

    /// A `Label` whose text starts where that of the rows with a tile does. A
    /// button colours its symbol itself, and greys it while it is off.
    private func rowLabel(_ title: String, symbol: String, isLink: Bool = false) -> some View {
        HStack(spacing: 12) {
            Group {
                if isLink { Image(systemName: symbol).foregroundStyle(.tint) } else { Image(systemName: symbol) }
            }
            .frame(width: TypeIcon.Size.regular.side).accessibilityHidden(true)
            Text(title)
        }
    }

    private struct SyncStatus {
        /// Nil while something runs.
        var symbol: String?
        var color = Color.accentColor
        let title: String
        var detail: String?
        /// What the server or iOS said about it.
        var message: String?
    }

    /// The one state that matters most: that nothing is sent, then what is
    /// running, then what went wrong, then when it last worked.
    private var syncStatus: SyncStatus {
        let last = model.server.lastSync
        let lastSync = last.map { "Last sync \($0.ago)" } ?? "Not synced yet"
        if model.server.isPaused {
            return SyncStatus(symbol: "pause.fill", color: .orange, title: "Paused", detail: lastSync)
        }
        if model.syncPausedByPlan {
            return SyncStatus(symbol: "pause.fill", color: .orange, title: "Sync paused", detail: model.syncPlanNotice)
        }
        if model.isUpdatingConnection {
            return SyncStatus(title: "Preparing sync", detail: "Checking Health access")
        }
        if model.continuedBackfillPending {
            return SyncStatus(title: "Starting", detail: "Keep PulsHealth open for the best progress.")
        }
        if model.typesBackfilling > 0 {
            let types = "\(model.typesBackfilling) type\(model.typesBackfilling == 1 ? "" : "s")"
            return SyncStatus(
                title: "Sending your history",
                detail: model.backfillRemaining.map { "\(types), about \($0.shortDuration) left" } ?? types)
        }
        if model.isSyncingAll { return SyncStatus(title: "Syncing", detail: lastSync) }
        if model.server.isRefused {
            return SyncStatus(symbol: "exclamationmark", color: .orange, title: "No longer accepted", detail: lastSync)
        }
        if let problem {
            return SyncStatus(
                symbol: "exclamationmark", color: problem.color, title: problem.title,
                // A type with nothing new counts as synced without asking the server.
                detail: problem.isOutOfReach ? nil : lastSync,
                message: problem.isOutOfReach ? nil : problem.message)
        }
        if let last { return SyncStatus(symbol: "checkmark", color: .green, title: "Synced \(last.ago)") }
        return SyncStatus(symbol: "clock", color: .gray, title: "Not synced yet")
    }

    /// Where the data goes, unless the page's title says it in full: a long
    /// title is cut off. For the PulsHealth server that is always here too,
    /// whatever it is called.
    private var address: String? {
        guard let address = model.server.address else { return nil }
        if address == model.server.name { return address.count > 18 || dynamicTypeSize > .large ? address : nil }
        return model.usesPulsHealthDatabase && model.server.name != model.server.automaticName
            ? "PulsHealth server · \(address)" : address
    }

    /// What keeps this server from getting data, newest evidence first: a
    /// type's sync error, then this session's Test Connection against that
    /// URL. A successful test after the last error outranks the error, which
    /// stays on the type until its next sync clears it.
    private var problem: (title: String, message: String, color: Color, isOutOfReach: Bool)? {
        let failed = model.statuses
            .compactMap { status -> (at: Date, message: String)? in
                guard let message = status.state.lastError else { return nil }
                return (status.state.lastErrorAt ?? .distantPast, message)
            }
            .max { $0.at < $1.at }
        let test = model.lastConnectionTest.flatMap { $0.url == model.appliedConfig.serverURL ? $0 : nil }
        if let failed, test.map({ !$0.result.isSuccess || $0.at < failed.at }) ?? true {
            if failed.message.hasPrefix(TransportError.networkPrefix) {
                return (
                    "Can’t reach the server", String(failed.message.dropFirst(TransportError.networkPrefix.count)), .red, true)
            }
            return ("\(model.typesFailed) type\(model.typesFailed == 1 ? "" : "s") failing", failed.message, .red, false)
        }
        if let test, !test.result.isSuccess {
            return ("Connection test failed", test.result.message, .orange, false)
        }
        return nil
    }

    /// Whether `error` is only what the status card already says about the
    /// whole server, so the type it stopped is waiting rather than failing.
    private func isWaiting(_ error: String?) -> Bool {
        guard let error else { return false }
        if model.server.isRefused { return TransportError.isRefusal(error) }
        return error.hasPrefix(TransportError.networkPrefix) && problem?.isOutOfReach == true
    }

    /// Types automatic syncs are skipping after a refused upload
    /// (`TypeSyncStatus.cooldownUntil`): named when there is one, counted
    /// when there are more. Each type's own row says until when.
    private var pausedSummary: String? {
        let paused = model.statuses.filter(\.isPaused)
        guard let first = paused.first else { return nil }
        if paused.count == 1, let time = first.pausedUntilTime {
            return "\(first.descriptor.displayName) paused until \(time) after a refused upload. Sync Now retries."
        }
        return "\(paused.count) types paused after refused uploads. Sync Now retries."
    }

    /// iOS 27 limited history access: some types can be read, and so
    /// synced, only from a recent date on. Calm, not a fault — it is the
    /// user's choice — but the server's charts would otherwise just look
    /// short, so it says which types, since when, and the way to widen it.
    /// Nothing else is needed after that: the next sync notices the wider
    /// access and reads the rest of the history (`ReadableHistory`).
    @ViewBuilder private var limitedHistoryNotice: some View {
        if let summary = LimitedHistorySummary(model.readableHistory) {
            CardSection(
                "Limited Health history",
                subtitle: "iOS lets PulsHealth read \(summary.typesText) only from \(since(summary)), so older data has not been synced."
            ) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            } content: {
                Text("To sync all of it, open Settings → Privacy & Security → Health → PulsHealth and give each type Full Access. PulsHealth then syncs the earlier history by itself.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open Health Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    /// "Sep 1, 2026", or the span when types were limited on different days.
    private func since(_ summary: LimitedHistorySummary) -> String {
        if summary.isOneDay() {
            return summary.earliest.formatted(date: .abbreviated, time: .omitted)
        }
        return "between " + (summary.earliest..<summary.latest)
            .formatted(.interval.day().month(.abbreviated).year())
    }

    @ViewBuilder private var planLimitActions: some View {
        Menu {
            Button("Raw Samples", systemImage: "list.bullet.rectangle") { path.append(.rawSamples) }
            Button("Aggregates", systemImage: "chart.bar.xaxis") { path.append(.aggregates) }
        } label: {
            Text("Choose types")
        }
        .buttonStyle(.bordered)

        Button("View Pro") { model.showPro(model.syncProContext) }
            .filledButtonStyle()
    }

    // MARK: - What is sent

    /// The types that send raw samples, as applied: what needs attention
    /// first, the first few until Show All.
    private var rawSamplesSection: some View {
        let sorted = sortedStatuses
        let draft = HealthTypeCatalog.all.filter { model.config.enabledTypes.contains($0.identifier) }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        let shown = showsAllRaw ? sorted : Array(sorted.prefix(Self.collapsedRows))
        let draftShown = showsAllRaw ? draft : Array(draft.prefix(Self.collapsedRows))
        return Section {
            if model.isSettingUpInitialSync {
                if draft.isEmpty {
                    Text("No raw samples selected. Tap Edit to choose types.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(draftShown) { descriptor in
                    HStack(spacing: 12) { TypeIcon(descriptor); Text(descriptor.displayName) }
                }
                if model.config.enabledTypes.contains(HealthTypeCatalog.workoutIdentifier) {
                    LabeledContent("Workout route", value: model.config.includeWorkoutRoutes ? "On" : "Off")
                    LabeledContent("Heart rate, speed and laps", value: model.config.includeWorkoutEnhancedData ? "On" : "Off")
                }
                showAllButton(count: draft.count, expanded: $showsAllRaw)
            } else {
                if sorted.isEmpty {
                    Text("No raw samples are sent. Tap Edit to choose types.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                ForEach(shown) { status in
                    NavigationLink(value: SyncRoute.type(status.id)) {
                        TypeRow(status: status, isWaiting: isWaiting(status.state.lastError))
                    }
                }
                showAllButton(count: sorted.count, expanded: $showsAllRaw)
            }
        } header: {
            sectionHeader("Raw Samples", route: .rawSamples)
        }
    }

    /// The aggregated types, as applied, each with what it has and how far
    /// it has got.
    private var aggregatesSection: some View {
        let types = aggregatedTypes
        let shown = showsAllAggregates ? types : Array(types.prefix(Self.collapsedRows))
        return Section {
            if types.isEmpty {
                aggregatesEmptyState
            }
            ForEach(shown, id: \.identifier) { descriptor in
                NavigationLink(value: SyncRoute.aggregateType(descriptor.identifier)) {
                    if model.isSettingUpInitialSync {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(descriptor.displayName)
                            ForEach(model.config.aggregates.filter { $0.enabled && $0.typeIdentifier == descriptor.identifier }) { aggregate in
                                Text(aggregate.summaryLabel).font(.caption).foregroundStyle(.secondary)
                                if let date = aggregate.startDate {
                                    Text("From \(date.formatted(date: .abbreviated, time: .omitted))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    } else {
                        AggregatedTypeRow(descriptor: descriptor, isWaiting: { isWaiting($0) })
                    }
                }
            }
            showAllButton(count: types.count, expanded: $showsAllAggregates)
        } header: {
            sectionHeader("Aggregates", route: .aggregates)
        }
    }

    /// No aggregates applied: what they are for, and the one tap that gives
    /// every raw measurement its daily one (a staged edit, like any other).
    private var aggregatesEmptyState: some View {
        let raw = model.config.enabledTypes
        let missing = model.aggregateList(.sync).missingDailyDefaults(for: raw)
        return Group {
            Text("A daily total or average for each measurement, computed on this iPhone.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            // Nothing to match (no raw measurements, or already matched and
            // waiting for Apply): no button rather than a dead one.
            if missing > 0 {
                Button("Match Raw Samples") {
                    model.editAggregates(.sync) { $0.addDailyDefaults(for: raw) }
                }
            }
        }
    }

    /// The applied aggregates' types, by name.
    private var aggregatedTypes: [HealthTypeDescriptor] {
        Set((model.isSettingUpInitialSync ? model.config.aggregates.filter(\.enabled) : model.appliedConfig.aggregates).map(\.typeIdentifier))
            .compactMap(HealthTypeCatalog.descriptor(for:))
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    /// "Raw Samples ··· Edit", as Apple Health's Pinned header has it.
    private func sectionHeader(_ title: String, route: SyncRoute) -> some View {
        HStack {
            Text(title)
            Spacer()
            Button("Edit") { path.append(route) }
                .font(.subheadline)
                .textCase(nil)
                .accessibilityLabel("Edit \(title)")
        }
    }

    @ViewBuilder
    private func showAllButton(count: Int, expanded: Binding<Bool>) -> some View {
        if count > Self.collapsedRows {
            Button(expanded.wrappedValue ? "Show Less" : "Show All \(count)") {
                withAnimation { expanded.wrappedValue.toggle() }
            }
        }
    }

    /// Failing first, then backfilling, then by name: what needs attention
    /// before what is busy before the rest.
    private var sortedStatuses: [TypeSyncStatus] {
        func rank(_ status: TypeSyncStatus) -> Int {
            if status.state.lastError != nil || status.activity == .failed { return 0 }
            if status.activity == .backfilling { return 1 }
            return 2
        }
        return model.statuses.sorted {
            let (a, b) = (rank($0), rank($1))
            if a != b { return a < b }
            return $0.descriptor.displayName.localizedStandardCompare($1.descriptor.displayName) == .orderedAscending
        }
    }

    // MARK: - Links

    private var linksSection: some View {
        Section {
            if model.server.isConnected {
                NavigationLink(value: SyncRoute.connectionSettings) {
                    rowLabel("Connection settings", symbol: "gearshape", isLink: true)
                }
            }
            NavigationLink(value: SyncRoute.activity) {
                rowLabel("Activity", symbol: "text.alignleft", isLink: true)
            }
        }
    }
}

/// An aggregated type in the Connections tab: what it has ("Daily total, hourly
/// total") and how far it has got, from the applied configuration.
private struct AggregatedTypeRow: View {
    @Environment(AppModel.self) private var model
    let descriptor: HealthTypeDescriptor
    /// Whether the page already says this error about the whole server.
    let isWaiting: @MainActor (String) -> Bool

    var body: some View {
        let list = AggregateList(model.appliedConfig.aggregates)
        let status = AggregateStatus.combined(
            list.configs(for: descriptor.identifier).map(model.aggregateStatus))
        let waits = status.map { $0.isFailure && isWaiting($0.text) } ?? false
        HStack(spacing: 12) {
            TypeIcon(descriptor)
            VStack(alignment: .leading, spacing: 3) {
                Text(descriptor.displayName)
                Text([list.summary(for: descriptor.identifier), status.map { waits ? "waiting" : $0.isFailure ? "not synced" : $0.text.lowercasedFirst }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let status, status.isFailure, !waits {
                    Text(status.text).font(.caption2).foregroundStyle(.red).lineLimit(1)
                }
            }
        }
    }
}

struct TypeRow: View {
    let status: TypeSyncStatus
    /// Stopped only because the whole server is out of reach, which the page
    /// says once, at the top.
    var isWaiting = false

    var body: some View {
        HStack(spacing: 12) {
            TypeIcon(status.descriptor)
            VStack(alignment: .leading, spacing: 3) {
                Text(status.descriptor.displayName)
                Text(detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                if let error = status.state.lastError, !isWaiting {
                    Text(error).font(.caption2).foregroundStyle(.red).lineLimit(2)
                }
                if status.isPaused, let paused = status.pausedUntilText {
                    Text("\(paused) · Sync Now retries")
                        .font(.caption2).foregroundStyle(.orange).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            activityBadge
        }
    }

    private var detail: String {
        let samples = status.state.totalSamplesExported
        return [
            "\(samples.compactString) sample\(samples == 1 ? "" : "s")",
            status.state.lastSyncAt.map { "synced \($0.ago)" },
            status.currentRate.map { "\(Int($0))/s" },
        ].compactMap(\.self).joined(separator: " · ")
    }

    @ViewBuilder private var activityBadge: some View {
        switch status.activity {
        case .backfilling:
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
                if let eta = status.estimatedSecondsRemaining {
                    Text(eta.shortDuration).font(.caption2)
                }
            }
        case .syncing:
            ProgressView().controlSize(.mini)
        case .failed where isWaiting:
            Text("waiting").font(.caption2).foregroundStyle(.secondary)
        case .failed where status.isPaused:
            Image(systemName: "pause.circle.fill").foregroundStyle(.orange)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
        case .idle:
            if status.state.backfillComplete {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .imageScale(.small)
            } else if status.state.anchorData == nil {
                Text("not synced").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

/// A Test Connection and what it ran against (`AppModel.testConnection`), so
/// the Connections tab's status card can attribute the result to the applied server
/// and ignore one run against a URL that was never saved.
struct ConnectionTestRecord: Equatable {
    let url: URL
    let result: ConnectionTestResult
    let at: Date
}

import SwiftUI
import PulsHealthSync

/// Screens the Connections tab pushes. A server's own (`personal`, its settings,
/// pickers, types and activity) show the one on screen, `AppModel.server`.
/// Value-based so `RootView`, which owns the
/// stack's path, can pop back to the Database screen when a pairing link is
/// accepted while another of them is on top.
enum SyncRoute: Hashable {
    case personal, account
    case addConnection, ownDatabase, share, pasteLink, requestData, history, managedDatabase
    case connectionSettings
    case contribution(UUID), deletion(UUID)
    case member(UUID)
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
    static var message: String { String(localized: "PulsHealth started before this iPhone was unlocked and couldn’t read its settings, so none are shown and nothing can be saved. Nothing is lost: close PulsHealth from the app switcher and open it again.") }

    var body: some View {
        CardSection(String(localized: "Settings not loaded"), subtitle: Self.message) {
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
                        Button { changePause { await $0.pause() } } label: {
                            Text("Pause", comment: "Button: stop syncing for now")
                        }.disabled(isChangingPause)
                    }
                    Button("Remove Connection", role: .destructive) { serverToRemove = model.server }
                }
            }
        }
        .navigationTitle(connectionTitle)
        .keepsLargeTitle()
        .fullScreenCover(item: $serverToRemove) { server in
            ConnectionRemovalView(server: server) {
                let removed = await model.removeConnection(server)
                if removed { model.sharing.returnToConnections = UUID() }
                return removed
            }
        }
        .refreshable {
            await model.syncNow(trigger: "pull-to-refresh")
        }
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

    private var connectionTitle: String {
        if model.isSettingUpInitialSync { return String(localized: "Review connection", comment: "Page title: check a new connection before its first sync") }
        return model.server.isConnected ? model.server.name : String(localized: "Connect server", comment: "Page title")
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
        CardSection(
            String(localized: "Ready for your first sync"),
            subtitle: String(localized: "Review your types and history, then tap Apply & Start Sync.", comment: "Apply & Start Sync is a button")
        ) {
            Image(systemName: "checklist").foregroundStyle(.tint)
        } content: {
            LabeledContent("Server", value: DatabaseSetup.databaseLabel(model.config.serverURL) ?? String(localized: "Server"))
            DatePicker("Sync data from", selection: Binding {
                model.subscriptions.hasPro ? model.config.startDate
                    : max(model.config.startDate, SyncAccessPolicy.free.earliestDate() ?? model.config.startDate)
            } set: { model.setSyncStartDate($0) }, in: ...Date(), displayedComponents: .date)
                .accessibilityIdentifier("initialSync.startDate")
            if !model.subscriptions.hasPro {
                Text(String(localized: "Free sync includes 5 types and the most recent 30 days. Pro unlocks more types and earlier history."))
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
                StatTile(label: String(localized: "Samples sent", comment: "Label above a number. Sample: one recorded measurement."), value: model.totalSamples.compactString)
                Divider()
                StatTile(label: String(localized: "Uploaded", comment: "Label above an amount of data, such as 12 MB"), value: model.totalBytes.byteString)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            if model.server.isPaused {
                actionRow(String(localized: "Resume", comment: "Button: go on syncing after a pause"), symbol: "play.fill") { changePause { await $0.resume() } }
                    .disabled(isChangingPause)
            } else if model.syncPausedByPlan {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { planLimitActions }
                    VStack(alignment: .leading, spacing: 12) { planLimitActions }
                }
                .padding(.vertical, 4)
            } else {
                actionRow(String(localized: "Sync Now", comment: "Button"), symbol: "arrow.triangle.2.circlepath") {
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
        let lastSync = last.map {
            String(localized: "Last sync \($0.ago)", comment: "%@ is how long ago, such as: 4 min. ago")
        } ?? String(localized: "Not synced yet")
        if model.server.isPaused {
            return SyncStatus(symbol: "pause.fill", color: .orange, title: String(localized: "Paused", comment: "Status of a connection"), detail: lastSync)
        }
        if model.syncPausedByPlan {
            return SyncStatus(symbol: "pause.fill", color: .orange, title: String(localized: "Sync paused", comment: "Status"), detail: model.syncPlanNotice)
        }
        if model.isUpdatingConnection {
            return SyncStatus(title: String(localized: "Preparing sync", comment: "Status"), detail: String(localized: "Checking Health access", comment: "Status. Health is Apple's app."))
        }
        if model.continuedBackfillPending {
            return SyncStatus(title: String(localized: "Starting", comment: "Status: the history is about to be sent"), detail: String(localized: "Keep PulsHealth open for the best progress."))
        }
        if model.typesBackfilling > 0 {
            let count = model.typesBackfilling
            return SyncStatus(
                title: String(localized: "Sending your history", comment: "Status. History: the health data recorded so far"),
                detail: model.backfillRemaining.map {
                    String(localized: "\(count) types, about \($0.shortDuration) left",
                           comment: "Health data types being sent, and a time such as 5 min")
                } ?? String(localized: "\(count) types", comment: "Number of health data types"))
        }
        if model.isSyncingAll { return SyncStatus(title: String(localized: "Syncing", comment: "Status of a connection"), detail: lastSync) }
        if model.server.isRefused {
            return SyncStatus(symbol: "exclamationmark", color: .orange, title: String(localized: "No longer accepted", comment: "Status of a connection: the server takes no more data from this iPhone"), detail: lastSync)
        }
        if let problem {
            return SyncStatus(
                symbol: "exclamationmark", color: problem.color, title: problem.title,
                // A type with nothing new counts as synced without asking the server.
                detail: problem.isWholeServer ? nil : lastSync,
                message: problem.message)
        }
        if let last { return SyncStatus(symbol: "checkmark", color: .green, title: String(localized: "Synced \(last.ago)", comment: "%@ is how long ago, such as: 4 min. ago")) }
        return SyncStatus(symbol: "clock", color: .gray, title: String(localized: "Not synced yet"))
    }

    /// Where the data goes, unless the page's title says it in full: a long
    /// title is cut off. For the PulsHealth server that is always here too,
    /// whatever it is called.
    private var address: String? {
        guard let address = model.server.address else { return nil }
        if address == model.server.name { return address.count > 18 || dynamicTypeSize > .large ? address : nil }
        return model.usesPulsHealthDatabase && model.server.name != model.server.automaticName
            ? "\(String(localized: "PulsHealth server")) · \(address)" : address
    }

    /// What keeps this server from getting data, newest evidence first: a
    /// type's sync error, then this session's Test Connection against that
    /// URL. A successful test after the last error outranks the error, which
    /// stays on the type until its next sync clears it.
    /// `isWholeServer`: every type is stopped by it, and the title says it all.
    private var problem: (title: String, message: String?, color: Color, isWholeServer: Bool)? {
        let failed = model.statuses
            .compactMap { status -> (at: Date, message: String, kind: SyncFailureKind)? in
                guard let message = status.state.lastError, let kind = status.state.failureKind else { return nil }
                return (status.state.lastErrorAt ?? .distantPast, message, kind)
            }
            .max { $0.at < $1.at }
        let test = model.lastConnectionTest.flatMap { $0.url == model.appliedConfig.serverURL ? $0 : nil }
        if let failed, test.map({ !$0.result.isSuccess || $0.at < failed.at }) ?? true {
            if failed.kind == .network { return (String(localized: "Can’t reach the server"), nil, .red, true) }
            if failed.kind == .rejectedToken { return (String(localized: "The server rejected the token", comment: "Token: the server's access key"), nil, .red, true) }
            return (String(localized: "\(model.typesFailed) types failing", comment: "Health data types that could not be sent"), failed.message, .red, false)
        }
        if let test, !test.result.isSuccess {
            return (String(localized: "Connection test failed"), test.result.message, .orange, false)
        }
        return nil
    }

    /// Whether an error of this kind is only what the status card already says about the
    /// whole server, so the type it stopped is waiting rather than failing.
    private func isWaiting(_ kind: SyncFailureKind?) -> Bool {
        guard let kind else { return false }
        if model.server.isRefused { return kind.isRefusal }
        guard problem?.isWholeServer == true else { return false }
        return kind == .network || kind == .rejectedToken
    }

    /// Types automatic syncs are skipping after a refused upload
    /// (`TypeSyncStatus.cooldownUntil`): named when there is one, counted
    /// when there are more. Each type's own row says until when.
    private var pausedSummary: String? {
        let paused = model.statuses.filter { $0.isPaused && !isWaiting($0.state.failureKind) }
        guard let first = paused.first else { return nil }
        if paused.count == 1, let time = first.pausedUntilTime {
            return String(
                localized: "The server refused \(first.descriptor.localizedName). PulsHealth tries again at \(time), or when you tap Sync Now.",
                comment: "A health data type, then a time such as 3:40 PM. Sync Now is a button.")
        }
        return String(
            localized: "\(paused.count) types paused after refused uploads. Sync Now retries.",
            comment: "Health data types. Sync Now is a button.")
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
                String(localized: "Limited Health history", comment: "Health is Apple's app"),
                subtitle: limitedHistoryText(summary)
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

    /// Since "Sep 1, 2026", or a span when types were limited on different days.
    private func limitedHistoryText(_ summary: LimitedHistorySummary) -> String {
        if summary.isOneDay() {
            let day = summary.earliest.shown(date: .abbreviated, time: .omitted)
            return String(
                localized: "iOS lets PulsHealth read \(summary.typesText) only from \(day), so older data has not been synced.",
                comment: "A list of health data types, then a date")
        }
        let span = (summary.earliest..<summary.latest).shown(.interval.day().month(.abbreviated).year())
        return String(
            localized: "iOS lets PulsHealth read \(summary.typesText) only from a date in \(span), so older data has not been synced.",
            comment: "A list of health data types, then a span of dates, such as Sep 1 – 12, 2026: each type starts on a day in it")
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
            .sorted { $0.localizedName.localizedStandardCompare($1.localizedName) == .orderedAscending }
        let shown = showsAllRaw ? sorted : Array(sorted.prefix(Self.collapsedRows))
        let draftShown = showsAllRaw ? draft : Array(draft.prefix(Self.collapsedRows))
        return Section {
            if model.isSettingUpInitialSync {
                if draft.isEmpty {
                    Text("No raw samples selected. Tap Edit to choose types.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach(draftShown) { descriptor in
                    HStack(spacing: 12) { TypeIcon(descriptor); Text(descriptor.localizedName) }
                }
                if model.config.enabledTypes.contains(HealthTypeCatalog.workoutIdentifier) {
                    LabeledContent("Workout route", value: onOff(model.config.includeWorkoutRoutes))
                    LabeledContent("Heart rate, speed and laps", value: onOff(model.config.includeWorkoutEnhancedData))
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
                        TypeRow(status: status, isWaiting: isWaiting(status.state.failureKind))
                    }
                }
                showAllButton(count: sorted.count, expanded: $showsAllRaw)
            }
        } header: {
            sectionHeader(
                String(localized: "Raw Samples", comment: "Heading: single recorded measurements"),
                editLabel: String(localized: "Edit Raw Samples"), route: .rawSamples)
        }
    }

    private func onOff(_ isOn: Bool) -> String {
        isOn ? String(localized: "On", comment: "A setting is switched on")
            : String(localized: "Off", comment: "A setting is switched off")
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
                            Text(descriptor.localizedName)
                            ForEach(model.config.aggregates.filter { $0.enabled && $0.typeIdentifier == descriptor.identifier }) { aggregate in
                                Text(aggregate.localizedSummaryLabel).font(.caption).foregroundStyle(.secondary)
                                if let date = aggregate.startDate {
                                    Text("From \(date.shown(date: .abbreviated, time: .omitted))", comment: "The date an aggregate starts on")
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
            sectionHeader(
                String(localized: "Aggregates", comment: "Heading: computed values such as daily totals"),
                editLabel: String(localized: "Edit Aggregates"), route: .aggregates)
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
            .sorted { $0.localizedName.localizedStandardCompare($1.localizedName) == .orderedAscending }
    }

    /// "Raw Samples ··· Edit", as Apple Health's Pinned header has it.
    private func sectionHeader(_ title: String, editLabel: String, route: SyncRoute) -> some View {
        HStack {
            Text(title)
            Spacer()
            Button("Edit") { path.append(route) }
                .font(.subheadline)
                .textCase(nil)
                .accessibilityLabel(editLabel)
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
            return $0.descriptor.localizedName.localizedStandardCompare($1.descriptor.localizedName) == .orderedAscending
        }
    }

    // MARK: - Links

    private var linksSection: some View {
        Section {
            if model.server.isConnected {
                NavigationLink(value: SyncRoute.connectionSettings) {
                    rowLabel(String(localized: "Connection settings"), symbol: "gearshape", isLink: true)
                }
            }
            NavigationLink(value: SyncRoute.activity) {
                rowLabel(String(localized: "Activity", comment: "The app's log of what it synced, not exercise"), symbol: "text.alignleft", isLink: true)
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
    let isWaiting: @MainActor (SyncFailureKind?) -> Bool

    var body: some View {
        let list = AggregateList(model.appliedConfig.aggregates)
        let status = AggregateStatus.combined(
            list.configs(for: descriptor.identifier).map(model.aggregateStatus))
        let waits = isWaiting(status?.failureKind)
        HStack(spacing: 12) {
            TypeIcon(descriptor)
            VStack(alignment: .leading, spacing: 3) {
                Text(descriptor.localizedName)
                Text([list.summary(for: descriptor.identifier), status.map { state($0, waits: waits) }]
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

    private func state(_ status: AggregateStatus, waits: Bool) -> String {
        if waits { return String(localized: "waiting", comment: "Status of a type, after a dot: it is sent once the server answers again") }
        if status.isFailure { return String(localized: "not synced", comment: "Status of a type, after a dot or alone") }
        return status.text.lowercasedFirst
    }
}

struct TypeRow: View {
    let status: TypeSyncStatus
    /// Stopped only because the whole server is out of reach or refuses the
    /// token, which the page says once, at the top.
    var isWaiting = false

    var body: some View {
        HStack(spacing: 12) {
            TypeIcon(status.descriptor)
            VStack(alignment: .leading, spacing: 3) {
                Text(status.descriptor.localizedName)
                Text(detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                if let error = status.state.lastError, !isWaiting {
                    Text(error).font(.caption2).foregroundStyle(.red).lineLimit(2)
                }
                if status.isPaused, !isWaiting, let paused = status.pausedUntilText {
                    Text(verbatim: "\(paused) · \(String(localized: "Sync Now retries", comment: "Sync Now is a button: tapping it tries again"))")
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
            // From 10,000 on the number is short: "12K".
            samples < 10_000
                ? String(localized: "\(samples) samples", comment: "Recorded measurements")
                : String(localized: "\(samples.compactString) samples", comment: "Recorded measurements. %@ is a short number of 10,000 or more, such as 12K or 1.3M."),
            status.state.lastSyncAt.map {
                String(localized: "synced \($0.ago)", comment: "After a dot. %@ is how long ago, such as: 4 min. ago")
            },
            status.currentRate.map { String(localized: "\(String(Int($0)))/s", comment: "Samples sent per second, short") },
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

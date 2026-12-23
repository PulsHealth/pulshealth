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
    /// The Database screen; `scan` opens the pairing scanner on arrival, and
    /// `choice` is the option picked on the first-time screen (`SyncIntro`).
    case server(scan: Bool, choice: DatabaseDestination? = nil)
    /// What the server gets (the Data section's Edit).
    case data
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
/// one row per type, with Edit for the picker — and the way to
/// the Database and Activity screens.
struct SyncView: View {
    /// The stack's path, owned by `RootView` (a pairing link pushes onto it
    /// from outside); the first-time screen pushes the Database screen
    /// through it so its choices can be buttons rather than list rows, and
    /// the Data section's Edit pushes the picker the same way.
    @Binding var path: [SyncRoute]
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var serverToRemove: ServerModel?
    @State private var isChangingPause = false
    @State private var showsAllData = false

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
                dataSection
            } else {
                statusSection
                limitedHistoryNotice
                dataSection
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
        .refreshable { await model.syncNow(trigger: "pull-to-refresh") }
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
                if !model.server.isPaused, !model.syncPausedByPlan, let pausedSummary {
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
        error?.hasPrefix(TransportError.networkPrefix) == true && problem?.isOutOfReach == true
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
        Button("Choose Data") { path.append(.data) }
            .buttonStyle(.bordered)

        Button("View Pro") { model.showPro(model.syncProContext) }
            .filledButtonStyle()
    }

    // MARK: - What is sent

    /// What the server gets, one row per type whether it sends Raw Samples,
    /// Aggregates or both: as applied, or as chosen while a first sync is
    /// being set up. What needs attention first, the first few until Show All.
    private var dataSection: some View {
        let types = model.isSettingUpInitialSync ? model.chosenData(.sync) : appliedTypes
        let shown = showsAllData ? types : Array(types.prefix(Self.collapsedRows))
        return Section {
            if types.isEmpty {
                Text("Nothing is chosen yet. Tap Edit to choose data.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(shown) { type in
                if model.isSettingUpInitialSync {
                    LinkDataRow(icon: TypeIcon(type), name: type.displayName, detail: chosenDetail(type.identifier))
                } else {
                    let status = model.statuses.first { $0.id == type.identifier }
                    NavigationLink(value: status == nil
                        ? SyncRoute.aggregateType(type.identifier) : SyncRoute.type(type.identifier)
                    ) {
                        SyncedTypeRow(descriptor: type, status: status, isWaiting: { isWaiting($0) })
                    }
                }
            }
            if types.count > Self.collapsedRows {
                Button(showsAllData ? "Show Less" : "Show All \(types.count)") {
                    withAnimation { showsAllData.toggle() }
                }
            }
        } header: {
            HStack {
                Text("Data")
                Spacer()
                Button("Edit") { path.append(.data) }
                    .font(.subheadline)
                    .textCase(nil)
                    .accessibilityLabel("Edit data")
            }
        }
    }

    /// "Raw Samples, daily average", and what goes with each workout.
    private func chosenDetail(_ type: String) -> String {
        let extras = type != HealthTypeCatalog.workoutIdentifier ? [] : [
            model.config.includeWorkoutRoutes ? "route" : nil,
            model.config.includeWorkoutEnhancedData ? "heart rate, speed and laps" : nil,
        ].compactMap { $0 }
        return ([model.dataSummary(type, in: .sync)] + extras).joined(separator: ", ")
    }

    /// Failing first, then backfilling, then by name: what needs attention
    /// before what is busy before the rest.
    private var appliedTypes: [HealthTypeDescriptor] {
        let statuses = Dictionary(model.statuses.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let list = AggregateList(model.appliedConfig.aggregates)
        func rank(_ type: String) -> Int {
            let status = statuses[type]
            let aggregates = AggregateStatus.combined(list.configs(for: type).map(model.aggregateStatus))
            if status?.state.lastError != nil || status?.activity == .failed || aggregates?.isFailure == true { return 0 }
            return status?.activity == .backfilling ? 1 : 2
        }
        return Set(statuses.keys).union(list.typeIdentifiers)
            .compactMap(HealthTypeCatalog.descriptor(for:))
            .map { (type: $0, rank: rank($0.identifier)) }
            .sorted {
                if $0.rank != $1.rank { return $0.rank < $1.rank }
                return $0.type.displayName.localizedStandardCompare($1.type.displayName) == .orderedAscending
            }
            .map(\.type)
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

/// A type a server gets: what is sent of it, how recent that is, and what is
/// wrong. The counts are on the type's own page.
private struct SyncedTypeRow: View {
    @Environment(AppModel.self) private var model
    let descriptor: HealthTypeDescriptor
    /// Its raw samples; nil when only Aggregates are sent.
    let status: TypeSyncStatus?
    /// Whether an error is only that the whole server is out of reach, which
    /// the page says once, at the top.
    let isWaiting: @MainActor (String) -> Bool

    private var aggregates: AggregateStatus? {
        AggregateStatus.combined(
            AggregateList(model.appliedConfig.aggregates).configs(for: descriptor.identifier).map(model.aggregateStatus))
    }

    /// Every error of this type, the raw samples' first.
    private var errors: [String] {
        [status?.state.lastError, aggregates.flatMap { $0.isFailure ? $0.text : nil }].compactMap { $0 }
    }

    var body: some View {
        HStack(spacing: 12) {
            TypeIcon(descriptor)
            VStack(alignment: .leading, spacing: 3) {
                Text(descriptor.displayName)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if let error = errors.first(where: { !isWaiting($0) }) {
                    Text(error).font(.caption2).foregroundStyle(.red).lineLimit(2)
                }
                if let status, status.isPaused, let paused = status.pausedUntilText {
                    Text("\(paused) · Sync Now retries")
                        .font(.caption2).foregroundStyle(.orange).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            badge
        }
    }

    /// "Raw Samples, daily average · synced 2 min ago".
    private var detail: String {
        let what = [
            status == nil ? nil : "Raw Samples",
            AggregateList(model.appliedConfig.aggregates).summary(for: descriptor.identifier)
                .map { status == nil ? $0 : $0.lowercasedFirst },
        ].compactMap { $0 }.joined(separator: ", ")
        let progress: String? = if let status {
            status.state.lastSyncAt.map { "synced \($0.ago)" }
        } else if let aggregates, !aggregates.isFailure {
            aggregates.text.lowercasedFirst
        } else {
            nil
        }
        return [what, progress].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder private var badge: some View {
        if let status, status.activity == .backfilling {
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
                if let eta = status.estimatedSecondsRemaining {
                    Text(eta.shortDuration).font(.caption2)
                }
            }
        } else if status?.activity == .syncing {
            ProgressView().controlSize(.mini)
        } else if let status, status.isPaused {
            Image(systemName: "pause.circle.fill").foregroundStyle(.orange)
        } else if !errors.isEmpty, errors.allSatisfy({ isWaiting($0) }) {
            Text("waiting").font(.caption2).foregroundStyle(.secondary)
        } else if !errors.isEmpty || status?.activity == .failed {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
        } else if let status, status.state.backfillComplete {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).imageScale(.small)
        } else if let status, status.state.anchorData == nil {
            Text("not synced").font(.caption2).foregroundStyle(.secondary)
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

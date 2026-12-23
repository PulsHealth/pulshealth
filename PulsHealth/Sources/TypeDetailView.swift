import SwiftUI
import PulsHealthSync

/// Connections → type: everything we know about one type's sync state
/// (`TypeSyncDetailsSections`), under the type's name.
struct TypeDetailView: View {
    @Environment(AppModel.self) private var model
    let status: TypeSyncStatus

    var body: some View {
        List {
            TypeSyncDetailsSections(status: status)
            if let aggregates = AggregateList(model.appliedConfig.aggregates).summary(for: status.id) {
                Section {
                    NavigationLink(value: SyncRoute.aggregateType(status.id)) {
                        LabeledContent("Aggregates", value: aggregates)
                    }
                }
            }
        }
        .navigationTitle(status.descriptor.displayName)
        .navigationBarTitleDisplayMode(.large)
    }
}

extension TypeSyncStatus.Activity {
    /// The word a person reads, not the enum case.
    var label: String {
        switch self {
        case .idle: "Idle"
        case .backfilling: "Backfilling"
        case .syncing: "Syncing"
        case .failed: "Failed"
        }
    }

    var color: Color {
        switch self {
        case .idle: .secondary
        case .backfilling, .syncing: .accentColor
        case .failed: .red
        }
    }
}

extension TypeSyncStatus {
    /// "Paused until 3:40 PM" while automatic syncs skip this type after an
    /// upload failed in a way a retry cannot fix (`cooldownUntil`), nil
    /// otherwise. The weekday is added when the pause runs past today (it
    /// can last six hours).
    var pausedUntilText: String? {
        pausedUntilTime.map { "Paused until \($0)" }
    }

    /// The end of the pause alone: "3:40 PM", or "Mon 1:10 AM".
    var pausedUntilTime: String? {
        guard let until = cooldownUntil else { return nil }
        return Calendar.current.isDateInToday(until)
            ? until.formatted(date: .omitted, time: .shortened)
            : until.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    /// Cooling down and not running now: a Sync Now in progress overrides it.
    var isPaused: Bool {
        cooldownUntil != nil && activity != .syncing && activity != .backfilling
    }
}

/// How one type's sync is going, as `Section`s for a `List`: four numbers, the
/// last error if there is one, the two actions, and everything else under
/// Technical details. The server stats refresh and the reset confirmation are
/// attached here, not to the host.
struct TypeSyncDetailsSections: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let status: TypeSyncStatus
    @State private var confirmReset = false

    private var state: TypeSyncState { status.state }
    private var isActivitySummary: Bool { HealthTypeCatalog.isActivitySummary(status.id) }

    /// Reconciliation needs a kind the engine can digest *and* a server that
    /// advertises `digest` + `uuids`; unknown capabilities hide the control.
    private var supportsReconciliation: Bool {
        [.quantity, .category, .workout].contains(status.descriptor.kind)
            && model.serverSupportsReconciliation
    }

    @ViewBuilder var body: some View {
        Section {
            LazyVGrid(columns: gridColumns, spacing: 16) {
                StatTile(label: "Last sync", value: state.lastSyncAt?.relativeString ?? "Never")
                StatTile(
                    label: isActivitySummary ? "Days sent" : "Readings sent",
                    value: state.totalSamplesExported.compactString)
                StatTile(label: "Oldest", value: day(state.earliestExported))
                StatTile(label: "Newest", value: day(state.latestExported))
            }
            .padding(.vertical, 6)
            if status.isPaused {
                StatusDot(text: status.pausedUntilText ?? "Paused", color: .orange)
            } else if status.activity != .idle {
                StatusDot(text: status.activity.label, color: status.activity.color)
            }
            if let eta = status.estimatedSecondsRemaining {
                LabeledContent("Time left", value: "About \(eta.shortDuration)")
            }
        }
        .task { if model.serverSupportsStats { await model.refreshServerStats() } }
        .onChange(of: model.serverSupportsStats) { _, supported in
            if supported { Task { await model.refreshServerStats() } }
        }

        if let error = state.lastError { errorSection(error) }

        Section {
            Button("Sync Now") {
                Task { await model.syncOne(status.id) }
            }
            .disabled(status.activity != .idle)
            Button("Send Everything Again", role: .destructive) { confirmReset = true }
                // A reset under a running sync is undone by that run's next
                // state write; the engine refuses it, and the button says so.
                .disabled(status.activity != .idle)
                // On the button, not the sections: a modifier on the whole
                // builder would attach one dialog per section.
                .confirmationDialog(
                    isActivitySummary
                        ? "Send all \(status.descriptor.displayName) data again from the start date? Days already on your server are updated."
                        : "Send all \(status.descriptor.displayName) data again from the start date? Your server skips what it already has.",
                    isPresented: $confirmReset, titleVisibility: .visible
                ) {
                    Button("Send Again", role: .destructive) {
                        Task {
                            await model.resetType(status.id)
                            await model.syncOne(status.id)
                        }
                    }
                }
        }

        Section {
            DisclosureGroup("Technical details") {
                progressRows
                databaseRows
                if supportsReconciliation { reconcileRow }
            }
        }
    }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), alignment: .top), count: dynamicTypeSize.isAccessibilitySize ? 1 : 2)
    }

    private func day(_ date: Date?) -> String {
        date?.formatted(date: .abbreviated, time: .omitted) ?? "None"
    }

    private func errorSection(_ error: String) -> some View {
        Section("Last error") {
            Text(error).font(.subheadline).foregroundStyle(.red)
            if let at = state.lastErrorAt {
                LabeledContent("At", value: at.formatted(date: .abbreviated, time: .shortened))
            }
            if status.isPaused, let paused = status.pausedUntilText {
                LabeledContent("Automatic sync") {
                    HStack(spacing: 8) {
                        Text(paused)
                        DetailsButton(label: "About paused syncs") {
                            Text("Trying again would not fix this upload, so automatic syncs skip this type for now. Each failure in a row doubles the wait, up to 6 hours.")
                            Text("Sync Now tries again right away. Changing the server settings also lifts the pause.")
                        }
                    }
                }
            }
        }
    }

    // MARK: - Technical details

    @ViewBuilder private var progressRows: some View {
        LabeledContent("First sync complete", value: state.backfillComplete ? "Yes" : "No")
        if !isActivitySummary {
            LabeledContent("Anchor", value: state.anchorData.map { "\($0.count) bytes" } ?? "None")
            LabeledContent("Deletions sent", value: state.totalDeletionsExported.formatted())
        }
        LabeledContent("Uploads", value: state.totalBatchesUploaded.formatted())
        LabeledContent("Uploaded (gzip)", value: state.totalBytesUploaded.byteString)
        if let rate = status.currentRate {
            LabeledContent("Current rate", value: "\(Int(rate)) readings/s")
        }
        if let duration = state.lastSyncDuration {
            LabeledContent("Last upload took", value: duration.shortDuration)
        }
        // Only a server that reports its counts fills these in, and only for
        // a batch that carried this type alone.
        if let accepted = state.lastBatchAccepted {
            LabeledContent("New in last upload", value: accepted.formatted())
        }
        if let duplicates = state.lastBatchDuplicates {
            LabeledContent("Already on the server", value: duplicates.formatted())
        }
        if let latency = state.lastObservedLatency {
            LabeledContent("Delay to upload", value: latency.shortDuration)
        }
    }

    /// From GET /v1/stats, which only a server advertising `stats` offers; a
    /// past reconciliation stays visible.
    @ViewBuilder private var databaseRows: some View {
        if model.serverSupportsStats {
            if let stats = model.serverStats[status.id] {
                LabeledContent("Rows on the server", value: Int(stats.rows).formatted())
                LabeledContent("Uploads received", value: Int(stats.batches).formatted())
                LabeledContent("Oldest on the server", value: day(stats.earliest))
                LabeledContent("Newest on the server", value: day(stats.latest))
                if let at = stats.lastBatchAt {
                    LabeledContent("Last received", value: at.relativeString)
                }
            } else if let error = model.serverStatsError {
                Text("Server numbers unavailable: \(error)").font(.subheadline).foregroundStyle(.secondary)
            } else {
                LabeledContent("Rows on the server", value: "None")
            }
        }
        if let at = state.lastReconcileAt {
            LabeledContent("Last reconciliation") {
                VStack(alignment: .trailing) {
                    Text(at.relativeString)
                    if let summary = state.lastReconcileSummary {
                        Text(summary).font(.caption)
                    }
                }
            }
        }
    }

    private var reconcileRow: some View {
        let running = model.reconciling.contains(status.id)
        return HStack {
            Button(running ? "Reconciling…" : "Reconcile with Server") {
                Task { await model.reconcile(status.id) }
            }
            .buttonStyle(.borderless)
            .disabled(running)
            Spacer()
            if running { ProgressView() }
            DetailsButton(label: "About reconciling") {
                Text("Compares each month on this iPhone with your server, sends anything missing, and removes what Health no longer has.")
                Text("A month Health returns nothing for is left alone: a type whose Health access is off reads the same as one with no data.")
            }
        }
    }
}

#if DEBUG
/// `-PulsPreviewTypeSync YES`: a type's sync page from invented progress, for
/// screenshots without a server.
struct TypeSyncPreview: View {
    var body: some View {
        var state = TypeSyncState(identifier: "HKQuantityTypeIdentifierHeartRate")
        state.anchorData = Data(count: 512)
        state.backfillComplete = true
        state.earliestExported = Date().addingTimeInterval(-3 * 365 * 86_400)
        state.latestExported = Date().addingTimeInterval(-1_800)
        state.totalSamplesExported = 412_608
        state.totalDeletionsExported = 214
        state.totalBytesUploaded = 18_400_000
        state.totalBatchesUploaded = 431
        state.lastSyncAt = Date().addingTimeInterval(-1_500)
        state.lastSyncDuration = 0.8
        state.lastObservedLatency = 340
        state.lastBatchAccepted = 12
        state.lastBatchDuplicates = 0
        return NavigationStack {
            if let descriptor = HealthTypeCatalog.descriptor(for: state.identifier) {
                TypeDetailView(status: TypeSyncStatus(descriptor: descriptor, state: state, activity: .idle))
            }
        }
    }
}
#endif

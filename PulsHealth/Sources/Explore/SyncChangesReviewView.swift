import PulsHealthSync
import SwiftUI

/// Review the complete shared draft, including edits made outside Explore.
struct SyncChangesReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showsRaw = false
    @State private var showsAggregates = false
    @State private var showsSettings = false
    let onApply: () -> Void

    private var rawChanges: [String] {
        model.config.enabledTypes.symmetricDifference(model.appliedConfig.enabledTypes).sorted { name($0) < name($1) }
    }
    private var aggregateTypes: [String] {
        AggregateList.changedTypes(from: model.appliedConfig.aggregates, to: model.config.aggregates)
            .sorted { name($0) < name($1) }
    }
    private func name(_ identifier: String) -> String {
        HealthTypeCatalog.localizedName(for: identifier)
    }
    private func summary(added: Int, removed: Int) -> String {
        [added > 0 ? String(localized: "\(added) added", comment: "How many types or aggregates were added") : nil,
         removed > 0 ? String(localized: "\(removed) removed", comment: "How many types or aggregates were removed") : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }
    private var rawSummary: String {
        summary(added: model.config.enabledTypes.subtracting(model.appliedConfig.enabledTypes).count,
                removed: model.appliedConfig.enabledTypes.subtracting(model.config.enabledTypes).count)
    }
    private var aggregateSummary: String {
        let added = model.config.aggregates.filter { !model.appliedConfig.aggregates.contains($0) }
        let removed = model.appliedConfig.aggregates.filter { !model.config.aggregates.contains($0) }
        let changes = summary(added: added.count, removed: removed.count)
        return !added.isEmpty && removed.isEmpty && added.allSatisfy(\.isDailyDefault)
            ? "\(changes) · \(String(localized: "Daily", comment: "Every aggregate added is a daily one"))" : changes
    }

    private var canApply: Bool {
        guard model.config.serverURL != nil, !model.stateFileUnreadable else { return false }
        if model.isSettingUpInitialSync { return !model.config.observedTypeIdentifiers.isEmpty }
        return model.hasPendingChanges || model.hasPendingSettingsChanges
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                List {
                    Section {
                        LabeledContent("Server", value: model.config.serverURL == nil ? String(localized: "Not connected", comment: "In place of a server's name") : model.server.name)
                        LabeledContent("History from", value: model.config.startDate.formatted(date: .abbreviated, time: .omitted))
                    }
                    Section("Data to sync") {
                        if !rawChanges.isEmpty {
                            DisclosureGroup(isExpanded: $showsRaw) {
                                ForEach(rawChanges, id: \.self) { identifier in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(name(identifier))
                                            Text(model.config.enabledTypes.contains(identifier) ? "Add raw samples" : "Remove raw samples")
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Button("Undo") {
                                            if model.appliedConfig.enabledTypes.contains(identifier) {
                                                model.config.enabledTypes.insert(identifier)
                                            } else {
                                                model.config.enabledTypes.remove(identifier)
                                            }
                                        }.buttonStyle(.borderless)
                                            .accessibilityLabel("Undo raw sample changes for \(name(identifier))")
                                    }
                                }
                            } label: {
                                summaryRow(String(localized: "Raw Samples"), detail: rawSummary, symbol: "waveform.path.ecg")
                            }.accessibilityIdentifier("syncReview.raw")
                        }
                        if !aggregateTypes.isEmpty {
                            DisclosureGroup(isExpanded: $showsAggregates) {
                                ForEach(aggregateTypes, id: \.self) { identifier in
                                    DisclosureGroup(name(identifier)) {
                                        aggregateChanges(for: identifier)
                                        Button("Undo Aggregate Changes") {
                                            model.discardTypeAggregateChanges(identifier)
                                        }.buttonStyle(.borderless)
                                    }
                                }
                            } label: {
                                summaryRow(String(localized: "Aggregates"), detail: aggregateSummary, symbol: "chart.bar")
                            }.accessibilityIdentifier("syncReview.aggregates")
                        }
                        if rawChanges.isEmpty && aggregateTypes.isEmpty {
                            Text(model.isSettingUpInitialSync ? "Nothing selected yet" : "No data selection changes")
                                .foregroundStyle(.secondary)
                        }
                    }
                    let settings = SyncSettingsChanges(from: model.appliedConfig, to: model.config).lines
                    if !settings.isEmpty {
                        Section {
                            DisclosureGroup(isExpanded: $showsSettings) {
                                ForEach(Array(settings.enumerated()), id: \.offset) { Text($0.element) }
                            } label: {
                                summaryRow(
                                    String(localized: "Connection settings"),
                                    detail: String(localized: "\(settings.count) changes"), symbol: "slider.horizontal.3")
                            }
                        }
                    }
                }
                VStack(spacing: 4) {
                    if canApply { applyButton.filledButtonStyle() } else { applyButton.buttonStyle(UnavailableButtonStyle()) }
                    Button("Discard All Changes", role: .destructive) {
                        model.discardChanges()
                        dismiss()
                    }
                    .frame(minHeight: 44)
                }
                .fixedSize(horizontal: false, vertical: true)
                .linkBar()
            }
            .navigationTitle("Review Changes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Not Now") { dismiss() } } }
        }
    }

    private var applyButton: some View {
        Button(action: onApply) {
            Text(model.isSettingUpInitialSync ? "Apply & Start Sync" : "Apply Changes").frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .disabled(!canApply)
        .accessibilityIdentifier("syncReview.apply")
    }

    private func summaryRow(_ title: String, detail: String, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).foregroundStyle(.primary)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }.padding(.vertical, 6)
        } icon: { Image(systemName: symbol).foregroundStyle(.tint) }
    }

    @ViewBuilder private func aggregateChanges(for identifier: String) -> some View {
        let before = model.appliedConfig.aggregates.filter { $0.typeIdentifier == identifier }
        let after = model.config.aggregates.filter { $0.typeIdentifier == identifier }
        ForEach(before.filter { !after.contains($0) }) { config in
            VStack(alignment: .leading, spacing: 3) {
                Text("Remove: \(config.label)")
                aggregateOptions(config)
            }
        }
        ForEach(after.filter { !before.contains($0) }) { config in
            VStack(alignment: .leading, spacing: 3) {
                Text("Add: \(config.label)")
                aggregateOptions(config)
            }
        }
    }
    private func aggregateOptions(_ config: AggregateConfig) -> some View {
        Text([config.enabled ? String(localized: "On", comment: "This aggregate is switched on") : String(localized: "Off", comment: "This aggregate is switched off"),
              config.startDate.map { String(localized: "From \($0.formatted(date: .abbreviated, time: .omitted))", comment: "The date an aggregate starts at") }
                ?? String(localized: "Same history as Sync", comment: "The aggregate starts at the date set for all synced data"),
              String(localized: "Wait \((config.settleDelay / 60).rounded(.towardZero).fixed()) min for late data", comment: "Minutes a finished interval is held back, in case more readings arrive")].joined(separator: " · "))
            .font(.caption).foregroundStyle(.secondary)
    }
}

/// No credentials appear in review copy. Include every non-type setting that
/// may be committed by Apply, even when it was changed on another tab.
struct SyncSettingsChanges {
    let lines: [String]
    init(from old: SyncConfiguration, to new: SyncConfiguration) {
        var changes: [String] = []
        func value<T: Equatable>(_ name: String, _ before: T, _ after: T, render: (T) -> String) {
            if before != after {
                changes.append(String(localized: "\(name): \(render(before)) → \(render(after))", comment: "A setting, its old value and its new one"))
            }
        }
        func onOff(_ value: Bool) -> String {
            value ? String(localized: "On", comment: "A setting is switched on") : String(localized: "Off", comment: "A setting is switched off")
        }
        func number(_ value: Int) -> String { value.formatted(.number.grouping(.never)) }
        let notSet = String(localized: "Not set", comment: "In place of a name, email address, date of birth or sex")
        value(String(localized: "Server"), old.serverURL, new.serverURL) { DatabaseSetup.databaseLabel($0) ?? String(localized: "Not connected", comment: "In place of a server's address") }
        if old.authToken != new.authToken { changes.append(String(localized: "Server credentials updated")) }
        if old.signedInDatabaseURL != new.signedInDatabaseURL { changes.append(String(localized: "Server sign-in updated")) }
        value(String(localized: "History", comment: "A setting: the date synced data starts at"), old.startDate, new.startDate) { $0.formatted(date: .abbreviated, time: .omitted) }
        value(String(localized: "Workout route", comment: "A setting"), old.includeWorkoutRoutes, new.includeWorkoutRoutes, render: onOff)
        value(String(localized: "Heart rate, speed and laps"), old.includeWorkoutEnhancedData, new.includeWorkoutEnhancedData, render: onOff)
        value(String(localized: "Concurrent types", comment: "A setting: how many types of data sync at the same time"), old.maxConcurrentTypes, new.maxConcurrentTypes, render: number)
        value(String(localized: "Batch size", comment: "A setting: how many readings one upload holds"), old.batchSize, new.batchSize, render: number)
        value(String(localized: "Observer delay", comment: "A setting: how long the app waits after Health reports new data"), old.observerCoalesceWindow, new.observerCoalesceWindow) {
            String(localized: "\($0.formatted(.number.precision(.fractionLength(1...6)).grouping(.never))) seconds", comment: "The number always has decimals, such as 2.0")
        }
        value(String(localized: "Merged batch limit", comment: "A setting: the most readings in one upload that holds several types"), old.maxMergedBatchSamples, new.maxMergedBatchSamples, render: number)
        value(String(localized: "Workout point limit", comment: "A setting: the most route and heart rate points in one upload"), old.maxEnrichmentPointsPerBatch, new.maxEnrichmentPointsPerBatch, render: number)
        value(String(localized: "User ID"), old.userID, new.userID, render: { $0 })
        value(String(localized: "Name", comment: "A person's name"), old.userName, new.userName) { $0 ?? notSet }
        value(String(localized: "Email", comment: "An email address"), old.userEmail, new.userEmail) { $0 ?? notSet }
        value(String(localized: "Date of birth"), old.userDateOfBirth, new.userDateOfBirth) { $0?.formatted(date: .abbreviated, time: .omitted) ?? notSet }
        value(String(localized: "Biological sex"), old.userBiologicalSex, new.userBiologicalSex) { $0.map(Self.sex) ?? notSet }
        lines = changes
    }

    /// The stored word, as a person reads it.
    private static func sex(_ stored: String) -> String {
        switch stored {
        case "female": String(localized: "female", comment: "Biological sex")
        case "male": String(localized: "male", comment: "Biological sex")
        case "other": String(localized: "other", comment: "Biological sex")
        default: stored
        }
    }
}

/// A large button that cannot be used yet. iOS draws its own disabled styles
/// all but invisibly on a bar.
private struct UnavailableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.secondary)
            .frame(minHeight: 50)
            .background(Color(uiColor: .secondarySystemFill), in: shape)
    }

    /// As the filled style draws a large button.
    private var shape: AnyShape {
        if #available(iOS 26.0, *) { AnyShape(.capsule) } else { AnyShape(.rect(cornerRadius: 12)) }
    }
}

#if DEBUG && targetEnvironment(simulator)
/// Synthetic full-selection preview. This model is never started or applied.
struct SyncReviewFixtureView: View {
    @State private var model: AppModel = {
        let model = AppModel(subscriptions: SubscriptionStore(entitlementReader: { true }))
        model.config = model.appliedConfig
        model.config.enabledTypes = Set(HealthTypeCatalog.all.map(\.identifier))
        model.config.serverURL = URL(string: "https://example.invalid")
        model.config.aggregates = AggregateList.measurementTypes.compactMap { AggregateConfig.dailyDefault(for: $0.identifier) }
        model.isSettingUpInitialSync = true
        return model
    }()
    var body: some View {
        SyncChangesReviewView(onApply: {}).environment(model)
    }
}
#endif

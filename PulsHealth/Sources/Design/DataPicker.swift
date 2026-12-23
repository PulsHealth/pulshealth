import SwiftUI
import PulsHealthSync

/// Choosing health data, the same wherever it is done: on a server, in Export
/// and in Ask for data. Categories open in place, as in Explore. A tap on a
/// type chooses it; the menu at the end of a chosen one says how much of it.
/// The screens differ only in what they pass in.
struct DataPicker<Details: View, Extras: View, Choices: View>: View {
    var types = HealthTypeCatalog.all
    let isChosen: (String) -> Bool
    let choose: (_ types: [String], _ chosen: Bool) -> Void
    /// What is chosen of a type: "Raw Samples, daily average".
    let summary: (String) -> String
    var isLocked: (String) -> Bool = { _ in false }
    var unlock: () -> Void = {}
    /// Whether a type has a menu, and what is in it.
    let hasDetails: (HealthTypeDescriptor) -> Bool
    @ViewBuilder let details: (HealthTypeDescriptor) -> Details
    /// Rows under a chosen type.
    @ViewBuilder let extras: (HealthTypeDescriptor) -> Extras
    /// The menu at the top.
    @ViewBuilder let choices: () -> Choices

    @State private var searchText = ""
    @State private var opened: Set<HealthTypeDescriptor.Group> = []

    var body: some View {
        List {
            if searchText.isEmpty {
                ForEach(HealthTypeDescriptor.Group.inOrder, id: \.self) { group in
                    let members = types.filter { $0.group == group }
                    if !members.isEmpty { category(group, members) }
                }
            } else {
                results
            }
        }
        .listSectionSpacing(12)
        .navigationTitle("Choose data")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search data types")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu { choices() } label: { Label("Quick choices", systemImage: "ellipsis.circle") }
            }
        }
    }

    private var results: some View {
        let matches = types.filter { $0.matchesSearch(searchText) }
        return Section {
            if matches.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                ForEach(matches) { rows($0, showsCategory: true) }
            }
        }
    }

    private func category(_ group: HealthTypeDescriptor.Group, _ members: [HealthTypeDescriptor]) -> some View {
        let isOpen = opened.contains(group)
        let chosen = members.filter { isChosen($0.identifier) }.count
        return Section {
            Button {
                withAnimation { if opened.remove(group) == nil { opened.insert(group) } }
            } label: {
                HStack(spacing: 12) {
                    TypeIcon(group)
                    Text(group.rawValue).fontWeight(.semibold)
                    Spacer(minLength: 0)
                    if chosen > 0 {
                        Text("\(chosen) of \(members.count)")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // The name stays the label, so the count changing never renames the row.
            .accessibilityLabel(group.rawValue)
            .accessibilityValue(
                (chosen > 0 ? "\(chosen) of \(members.count) chosen, " : "") + (isOpen ? "Expanded" : "Collapsed"))
            if isOpen {
                ForEach(members) { rows($0, showsCategory: false) }
                Button(chosen == members.count ? "Choose None" : "Choose All") {
                    choose(members.map(\.identifier), chosen != members.count)
                }
                .accessibilityLabel("\(chosen == members.count ? "Choose None" : "Choose All") of \(group.rawValue)")
            }
        }
    }

    @ViewBuilder private func rows(_ type: HealthTypeDescriptor, showsCategory: Bool) -> some View {
        row(type, showsCategory: showsCategory)
        if isChosen(type.identifier) { extras(type) }
    }

    private func row(_ type: HealthTypeDescriptor, showsCategory: Bool) -> some View {
        let chosen = isChosen(type.identifier)
        let locked = !chosen && isLocked(type.identifier)
        let detail = chosen ? summary(type.identifier) : (showsCategory ? type.group.rawValue : nil)
        return HStack(spacing: 8) {
            Button {
                if locked { unlock() } else { choose([type.identifier], !chosen) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(chosen ? Color.accentColor : Color(.tertiaryLabel))
                        .accessibilityHidden(true)
                    TypeIcon(type, size: .small)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(type.displayName).foregroundStyle(Color.primary)
                        if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .opacity(locked ? 0.4 : 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(locked ? "\(type.displayName), locked" : type.displayName)
            .accessibilityValue(detail ?? "")
            .accessibilityAddTraits(chosen ? .isSelected : [])
            if chosen, hasDetails(type) {
                Menu { details(type) } label: {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.footnote.weight(.semibold))
                        .frame(width: 36, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("How much of \(type.displayName)")
            }
        }
        .padding(.vertical, 1)
    }
}

// MARK: - A server's data, or an export's

/// What a newly chosen type starts with.
enum DataPart: Hashable { case raw, daily }

/// The picker over a server's staged configuration or the export's draft.
/// A type is chosen while its Raw Samples or any Aggregates are.
struct HealthDataPicker: View {
    let scope: AggregateScope
    var adds = DataPart.raw

    var body: some View {
        // Outside the list's own view, so that a row can push a type's page.
        HealthDataList(scope: scope, adds: adds).aggregateTypeDestination(scope: scope)
    }
}

private struct HealthDataList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openAggregateType) private var openType
    let scope: AggregateScope
    let adds: DataPart
    /// Types with Aggregates someone set up, until removing them is confirmed.
    @State private var removing: [String]?

    var body: some View {
        DataPicker(
            isChosen: { model.isChosen($0, in: scope) },
            choose: { types, chosen in if chosen { add(types) } else { remove(types) } },
            summary: { model.dataSummary($0, in: scope) },
            isLocked: { scope == .sync && model.syncTypeRequiresPro($0) },
            unlock: { model.showPro(.syncTypes) },
            hasDetails: { AggregateConfig.dailyDefault(for: $0.identifier) != nil },
            details: { details($0.identifier) },
            extras: { if $0.identifier == HealthTypeCatalog.workoutIdentifier { WorkoutExtraRows(scope: scope) } },
            choices: { choices })
        // An alert: a dialog would point at the list rather than at what was tapped.
        .alert(
            "Remove the Aggregates you added too?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { types in
            Button("Remove", role: .destructive) { model.removeData(types, from: scope) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            if scope == .sync { Text("What is already on your server stays.") }
        }
    }

    private func add(_ types: [String]) { model.addData(types, as: adds, to: scope) }

    private func remove(_ types: [String]) {
        let list = model.aggregateList(scope)
        if types.contains(where: list.hasMoreThanDefault(type:)) { removing = types }
        else { model.removeData(types, from: scope) }
    }

    @ViewBuilder private func details(_ type: String) -> some View {
        let configs = model.aggregateList(scope).configs(for: type)
        Toggle("Raw Samples", isOn: Binding(
            get: { model.rawTypes(scope).contains(type) },
            set: { on in
                let raw = model.rawTypes(scope)
                model.setRawTypes(on ? raw.union([type]) : raw.subtracting([type]), in: scope)
            }))
        if !configs.contains(where: \.isDailyDefault), let daily = AggregateConfig.dailyDefault(for: type) {
            Toggle(daily.label, isOn: Binding(
                get: { false }, set: { _ in model.editAggregates(scope) { $0.add(daily) } }))
        }
        ForEach(configs) { config in
            Toggle(config.label, isOn: Binding(
                get: { true }, set: { _ in model.editAggregates(scope) { $0.remove(id: config.id) } }))
        }
        Divider()
        Button("More Aggregates…") { openType(type) }
    }

    @ViewBuilder private var choices: some View {
        let all = HealthTypeCatalog.all.map(\.identifier)
        let chosen = all.filter { model.isChosen($0, in: scope) }
        if scope == .export, !model.syncedTypes.isEmpty {
            Button("Same as Synced", systemImage: "arrow.triangle.2.circlepath") { add(Array(model.syncedTypes)) }
        }
        Button("Common Set", systemImage: "star") { add(all.filter(TypePresets.common.contains)) }
        Button("All Types", systemImage: "checkmark.circle") { add(all) }
        Button("Daily Aggregates for All Chosen", systemImage: "chart.bar") {
            model.editAggregates(scope) { $0.addDailyDefaults(for: chosen) }
        }
        .disabled(model.aggregateList(scope).missingDailyDefaults(for: chosen) == 0)
        Button("None", systemImage: "xmark.circle", role: .destructive) { remove(chosen) }
            .disabled(chosen.isEmpty)
    }
}

/// What can be added to each workout, under Workouts.
struct WorkoutExtraRows: View {
    @Environment(AppModel.self) private var model
    let scope: AggregateScope

    var body: some View {
        @Bindable var model = model
        @Bindable var export = model.export
        Toggle("Route", isOn: scope == .sync ? $model.config.includeWorkoutRoutes : $export.draft.includeWorkoutRoutes)
        Toggle(isOn: scope == .sync
            ? $model.config.includeWorkoutEnhancedData : $export.draft.includeWorkoutEnhancedData
        ) {
            HStack(spacing: 6) {
                Text("Heart rate, speed and laps").layoutPriority(1)
                EnhancedWorkoutInfoButton(
                    note: scope == .sync ? "Applies to workouts synced from now on." : "Makes the export larger.",
                    includesAge: scope == .sync)
            }
        }
    }
}

extension AppModel {
    func isChosen(_ type: String, in scope: AggregateScope) -> Bool {
        rawTypes(scope).contains(type) || aggregateList(scope).contains(type: type)
    }

    /// What is chosen in `scope`, in catalog order.
    func chosenData(_ scope: AggregateScope) -> [HealthTypeDescriptor] {
        let chosen = HealthTypeCatalog.all.filter { isChosen($0.identifier, in: scope) }
        return HealthTypeDescriptor.Group.inOrder.flatMap { group in chosen.filter { $0.group == group } }
    }

    /// "Raw Samples", "Daily average", "Raw Samples, daily average".
    func dataSummary(_ type: String, in scope: AggregateScope) -> String {
        let aggregates = aggregateList(scope).summary(for: type)
        guard rawTypes(scope).contains(type) else { return aggregates ?? "" }
        return aggregates.map { "Raw Samples, \($0.lowercasedFirst)" } ?? "Raw Samples"
    }

    func setRawTypes(_ types: Set<String>, in scope: AggregateScope) {
        switch scope {
        case .sync: setSyncRawTypes(types)
        case .export: export.draft.types = types
        }
    }

    /// Adds the types that are not chosen yet, and leaves the others as they
    /// are. One without a daily aggregate always comes as Raw Samples.
    func addData(_ types: [String], as part: DataPart, to scope: AggregateScope) {
        let new = types.filter { !isChosen($0, in: scope) }
        let daily = part == .daily ? new.filter { AggregateConfig.dailyDefault(for: $0) != nil } : []
        let raw = Set(new).subtracting(daily)
        if !raw.isEmpty { setRawTypes(rawTypes(scope).union(raw), in: scope) }
        if !daily.isEmpty { editAggregates(scope) { $0.addDailyDefaults(for: daily) } }
    }

    func removeData(_ types: [String], from scope: AggregateScope) {
        // Fewer types never need a plan, even when too many are left.
        switch scope {
        case .sync:
            var kept = config
            kept.enabledTypes.subtract(types)
            kept.aggregates.removeAll { types.contains($0.typeIdentifier) }
            config = kept
        case .export:
            export.draft.types.subtract(types)
            export.draft.aggregates.removeAll { types.contains($0.typeIdentifier) }
        }
    }
}

import SwiftUI
import PulsHealthSync

/// Choosing types of health data, the same wherever it is done: Raw Samples
/// and Aggregates on a server and in Export, and Request data.
/// Categories open in place, as in Explore, and a tap on a type chooses it. The
/// screens differ only in what they pass in.
struct DataPicker<Trailing: View, Extras: View, Choices: View>: View {
    let title: String
    let types: [HealthTypeDescriptor]
    let isChosen: (String) -> Bool
    let choose: (_ types: [String], _ chosen: Bool) -> Void
    /// What is chosen of a type, where there is a choice: "Daily average".
    var summary: (String) -> String? = { _ in nil }
    var isLocked: (String) -> Bool = { _ in false }
    var unlock: () -> Void = {}
    /// At the end of a chosen type.
    @ViewBuilder let trailing: (HealthTypeDescriptor) -> Trailing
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
        .navigationTitle(title)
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
                    Text(group.localizedName).fontWeight(.semibold)
                    Spacer(minLength: 0)
                    if chosen > 0 {
                        Text("\(chosen) of \(members.count)", comment: "How many of a category's types are chosen")
                            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    DisclosureChevron(isOpen: isOpen)
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // The name stays the label, so the count changing never renames the row.
            .accessibilityLabel(group.localizedName)
            .accessibilityValue(state(isOpen: isOpen, chosen: chosen, of: members.count))
            if isOpen {
                ForEach(members) { rows($0, showsCategory: false) }
                Button(chosen == members.count ? "Choose None" : "Choose All") {
                    choose(members.map(\.identifier), chosen != members.count)
                }
                .accessibilityLabel(
                    chosen == members.count
                        ? "Choose None of \(group.localizedName)" : "Choose All of \(group.localizedName)")
            }
        }
    }

    /// "3 of 12 chosen, Expanded", for VoiceOver.
    private func state(isOpen: Bool, chosen: Int, of count: Int) -> String {
        let disclosure = isOpen
            ? String(localized: "Expanded", comment: "A list section that is open")
            : String(localized: "Collapsed", comment: "A list section that is closed")
        guard chosen > 0 else { return disclosure }
        return [String(localized: "\(chosen) of \(count) chosen", comment: "How many of a category's types are chosen"), disclosure]
            .formatted(.list(type: .and, width: .narrow))
    }

    @ViewBuilder private func rows(_ type: HealthTypeDescriptor, showsCategory: Bool) -> some View {
        row(type, showsCategory: showsCategory)
        if isChosen(type.identifier) { extras(type) }
    }

    private func row(_ type: HealthTypeDescriptor, showsCategory: Bool) -> some View {
        let chosen = isChosen(type.identifier)
        let locked = !chosen && isLocked(type.identifier)
        let detail = chosen ? summary(type.identifier) : (showsCategory ? type.group.localizedName : nil)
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
                        Text(type.localizedName).foregroundStyle(Color.primary)
                        if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .opacity(locked ? 0.4 : 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                locked
                    ? String(localized: "\(type.localizedName), locked", comment: "A type of data that needs PulsHealth Pro")
                    : type.localizedName)
            .accessibilityValue(detail ?? "")
            .accessibilityAddTraits(chosen ? .isSelected : [])
            if chosen { trailing(type) }
        }
        .padding(.vertical, 1)
    }
}

// MARK: - A server's data, or an export's

/// The symbol of a row's trailing control, with room for a finger.
struct PickerRowSymbol: View {
    let name: String

    var body: some View {
        Image(systemName: name)
            .font(.footnote.weight(.semibold))
            .frame(width: 36, height: 36)
            .contentShape(Rectangle())
    }
}

/// Which types come as Raw Samples, on a server, in an export or in a request.
struct RawSamplesPicker: View {
    @Environment(AppModel.self) private var model
    let scope: AggregateScope

    /// Workouts have a page of their own in Export.
    private var types: [HealthTypeDescriptor] {
        HealthTypeCatalog.all.filter { scope != .export || $0.identifier != HealthTypeCatalog.workoutIdentifier }
    }

    var body: some View {
        DataPicker(
            title: String(localized: "Raw Samples"),
            types: types,
            isChosen: { model.rawTypes(scope).contains($0) },
            choose: choose,
            isLocked: { scope == .sync && model.syncTypeRequiresPro($0) },
            unlock: { model.showPro(.syncTypes) },
            trailing: { _ in EmptyView() },
            extras: {
                if $0.identifier == HealthTypeCatalog.workoutIdentifier {
                    if scope == .request { RequestedWorkoutExtraRows() } else { WorkoutExtraRows() }
                }
            },
            choices: {
                if scope == .export, !model.syncedTypes.isEmpty {
                    Button("Same as Synced", systemImage: "arrow.triangle.2.circlepath") {
                        choose(Array(model.syncedTypes), true)
                    }
                }
                // Both bring workouts along in Export too, though its list has none.
                Button("Common Set", systemImage: "star") { choose(Array(TypePresets.common), true) }
                Button("All Types", systemImage: "checkmark.circle") {
                    choose(HealthTypeCatalog.all.map(\.identifier), true)
                }
                Button("None", systemImage: "xmark.circle", role: .destructive) {
                    choose(types.map(\.identifier), false)
                }
                .disabled(model.rawTypes(scope).isDisjoint(with: types.map(\.identifier)))
            })
    }

    private func choose(_ chosen: [String], _ on: Bool) {
        switch (scope, on) {
        case (.sync, true): model.setSyncRawTypes(model.config.enabledTypes.union(chosen))
        // Fewer types never need a plan, even when too many are left.
        case (.sync, false): model.config.enabledTypes.subtract(chosen)
        case (.export, true): model.export.draft.types.formUnion(chosen)
        case (.export, false): model.export.draft.types.subtract(chosen)
        case (.request, true): model.sharing.requestDraft.raw.formUnion(chosen)
        case (.request, false): model.sharing.requestDraft.raw.subtract(chosen)
        }
    }
}

/// Which types come as Aggregates, on a server, in an export or in a request.
/// One that is chosen starts with its daily total or average; the menu at its
/// end has the others HealthKit allows for it, as many as wanted.
struct AggregatesPicker: View {
    let scope: AggregateScope

    var body: some View {
        // Outside the list's own view, so that a row can push a type's page.
        AggregatesList(scope: scope).aggregateTypeDestination(scope: scope)
    }
}

private struct AggregatesList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openAggregateType) private var openType
    let scope: AggregateScope
    /// Types with Aggregates someone set up, until removing them is confirmed.
    @State private var removing: [String]?

    var body: some View {
        let list = model.aggregateList(scope)
        DataPicker(
            title: String(localized: "Aggregates"),
            types: AggregateList.measurementTypes,
            isChosen: { list.contains(type: $0) },
            choose: choose,
            summary: { list.summary(for: $0) },
            isLocked: { scope == .sync && model.syncTypeRequiresPro($0) },
            unlock: { model.showPro(.syncTypes) },
            trailing: { type in
                Menu { amounts(type.identifier) } label: { PickerRowSymbol(name: "chevron.up.chevron.down") }
                    .menuActionDismissBehavior(.disabled)
                    .buttonStyle(.borderless)
                    .accessibilityLabel("\(type.localizedName) aggregates")
            },
            extras: { _ in EmptyView() },
            choices: {
                Button("Match Raw Samples", systemImage: "equal.circle") {
                    model.editAggregates(scope) { $0.addDailyDefaults(for: model.rawTypes(scope)) }
                }
                .disabled(list.missingDailyDefaults(for: model.rawTypes(scope)) == 0)
                Button("Common Set", systemImage: "star") { choose(Array(TypePresets.common), true) }
                Button("All Types", systemImage: "checkmark.circle") {
                    choose(AggregateList.measurementTypes.map(\.identifier), true)
                }
                Button("None", systemImage: "xmark.circle", role: .destructive) {
                    choose(Array(list.typeIdentifiers), false)
                }
                .disabled(list.configs.isEmpty)
            })
        // An alert: a dialog would point at the list rather than at what was tapped.
        .alert(
            "Remove the Aggregates you added too?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { types in
            Button("Remove", role: .destructive) { remove(types) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            if scope == .sync { Text("What is already on your server stays.") }
        }
    }

    /// What is common for the type, ticked where it has it, then its rarer
    /// ones. In an order that ticking never changes, since the menu stays
    /// open: a row that moved would be under the next tap.
    @ViewBuilder private func amounts(_ type: String) -> some View {
        let mine = model.aggregateList(scope).configs(for: type)
        let common = AggregateList([]).suggestions(for: type)
        ForEach(common, id: \.seriesIdentity) { config in
            let ticked = mine.first { $0.seriesIdentity == config.seriesIdentity }
            Toggle(config.label, isOn: Binding(
                get: { ticked != nil },
                set: { _ in
                    model.editAggregates(scope) { list in
                        if let ticked { list.remove(id: ticked.id) } else { list.add(config) }
                    }
                }))
        }
        ForEach(mine.filter { own in !common.contains { $0.seriesIdentity == own.seriesIdentity } }) { config in
            Toggle(config.label, isOn: Binding(
                get: { true }, set: { _ in model.editAggregates(scope) { $0.remove(id: config.id) } }))
        }
        Divider()
        Button("More Options…", systemImage: "slider.horizontal.3") { openType(type) }
    }

    private func choose(_ types: [String], _ on: Bool) {
        let list = model.aggregateList(scope)
        if on {
            let new = types.filter { !list.contains(type: $0) }
            model.editAggregates(scope) { $0.addDailyDefaults(for: new) }
        } else if types.contains(where: list.hasMoreThanDefault(type:)) {
            removing = types
        } else {
            remove(types)
        }
    }

    private func remove(_ types: [String]) {
        // Fewer types never need a plan, even when too many are left.
        switch scope {
        case .sync: model.config.aggregates.removeAll { types.contains($0.typeIdentifier) }
        case .export: model.export.draft.aggregates.removeAll { types.contains($0.typeIdentifier) }
        case .request: model.sharing.requestDraft.aggregates.removeAll { types.contains($0.typeIdentifier) }
        }
    }
}

/// What can be added to each workout a server gets, under Workouts. Export
/// has a page for the same.
private struct WorkoutExtraRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Toggle("Route", isOn: $model.config.includeWorkoutRoutes)
        Toggle(isOn: $model.config.includeWorkoutEnhancedData) {
            HStack(spacing: 6) {
                Text("Heart rate, speed and laps").layoutPriority(1)
                EnhancedWorkoutInfoButton(note: String(localized: "Applies to workouts synced from now on."), includesAge: true)
            }
        }
    }
}

/// The same for someone who is asked for their workouts.
private struct RequestedWorkoutExtraRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var sharing = model.sharing
        // A file has each workout without these.
        if model.requestDestination != .file {
            Toggle("Route", isOn: $sharing.requestDraft.includesRoutes)
            Toggle("Heart rate, speed and laps", isOn: $sharing.requestDraft.includesEnhancedWorkouts)
        }
    }
}

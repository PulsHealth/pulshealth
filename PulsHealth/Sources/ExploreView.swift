import SwiftUI
import PulsHealthSync

/// Screens the Explore tab pushes. `type` opens the per-type page
/// (`TypePageView`), with analysis and one-time export selection.
enum ExploreRoute: Hashable {
    case type(String)
}

/// The home tab: the catalog by category, the way Apple Health's Browse
/// screen lays it out, with what HealthKit holds for each type from
/// `ExploreModel` — the cheap facts for every row, the profile for the ones
/// that have been analyzed. Every type opens its page, whether it is synced
/// or not; turning sync on is the Connections tab's job.
///
/// The two Health-access cards live here, not on Sync, because they are about
/// what the app may read at all, server or no server.
///
/// Each category collapses from its header, and the toolbar menu expands or
/// collapses them all, hides types HealthKit holds nothing for, and picks the
/// order inside a category. All three are view preferences in UserDefaults —
/// category names and a sort, never health data.
struct ExploreView: View {
    @Binding var selection: ExploreRoute?
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var searchText = ""
    @FocusState private var searchFocused: Bool
    /// Collapsed categories, by raw name, comma-joined.
    @AppStorage("explore.collapsedGroups") private var collapsedGroups =
        HealthTypeDescriptor.Group.allCases.map(\.rawValue).sorted().joined(separator: ",")
    @AppStorage("explore.hidesEmptyTypes") private var hidesEmptyTypes = false
    @AppStorage("explore.sort") private var sort = ExploreSort.dataFirst

    var body: some View {
        List(selection: $selection) {
            searchField
            if searchText.isEmpty {
                accessCards
                catalog
            } else {
                searchResults
            }
        }
        .listStyle(.insetGrouped)
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle("Explore")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { optionsMenu }
        }
        .task {
            await model.explore.load()
            model.explore.refreshQuickFactsIfNeeded()
        }
        // The facts are read once per session; pulling re-reads them, so the
        // data-first order, Most Recent and the hidden types catch up.
        .refreshable { await model.explore.reloadQuickFacts() }
    }

    // MARK: - Search

    /// The list's first row, not `.searchable`: it sits under the large title
    /// and scrolls away with the content. A `.navigationBarDrawer` field can't
    /// do both on iOS 27 — `.automatic` starts collapsed until a pull down,
    /// and `.always` pins it and drops the large title — and the default
    /// placement is the bottom toolbar.
    private var searchField: some View {
        Section {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search data types", text: $searchText)
                    .focused($searchFocused)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !searchText.isEmpty {
                    Button("Clear Search", systemImage: "xmark.circle.fill") { searchText = "" }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(Color(.secondarySystemGroupedBackground), in: Capsule())
            .contentShape(Capsule())
            .onTapGesture { searchFocused = true }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
        .listSectionSpacing(.compact)
    }

    // MARK: - Cards

    @ViewBuilder private var accessCards: some View {
        if model.needsAuthorization && model.authorizationRequested {
            CardSection(
                "Health access incomplete",
                subtitle: "Some enabled data types haven't been authorized yet, so their syncs will fail."
            ) {
                // The Connections tab's Apply bar only appears while
                // changes are staged, so in this exact situation (types
                // added to the catalog after the first grant, or an
                // interrupted permission sheet) there was no button to
                // tap. Request access directly; the request is idempotent
                // and skips determined types.
                Button("Grant Health Access") {
                    Task { await model.requestAccessForEnabledTypesIfNeeded() }
                }
                .filledButtonStyle()
                .controlSize(.small)
                authorizationHint
            }
        }

        // A read denial is invisible to HealthKit's own API — after the
        // sheet, granted and denied report the same status, and a denied
        // read returns an empty set rather than an error. So nothing above
        // this fires: no banner, no failed type, no error. Every enabled
        // type finishing a sync with zero samples is the only evidence
        // left, and without this the app just looks idle and healthy.
        if model.readsLookBlocked {
            CardSection(
                "No data is coming through",
                subtitle: "Every enabled type has synced and returned nothing. Either Apple Health has no data for them yet, or read access was declined — iOS doesn't tell apps which. Check Settings → Privacy & Security → Health → PulsHealth."
            ) {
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

    @ViewBuilder private var authorizationHint: some View {
        if let hint = model.authorizationHint {
            Text(hint)
                .font(.footnote)
                .foregroundStyle(.orange)
        }
    }

    // MARK: - Catalog

    /// Every group, in this screen's own order; one left out hides its types.
    static let groups: [HealthTypeDescriptor.Group] = [
        .activity, .body, .heart, .respiratory, .sleep, .workouts, .vitals, .nutrition,
        .symptoms, .cycle, .other,
    ]

    @ViewBuilder private var catalog: some View {
        let visibleGroups = Self.groups.filter { !visibleTypes(in: $0).isEmpty }
        if visibleGroups.isEmpty {
            // Only reachable with Hide Types Without Data on.
            ContentUnavailableView {
                Label("No Health Data", systemImage: "heart.text.square")
            } description: {
                Text("Apple Health has nothing for any type PulsHealth can read, or access hasn't been allowed.")
            } actions: {
                Button("Show All Types") { hidesEmptyTypes = false }
            }
        } else {
            ForEach(visibleGroups, id: \.self) { group in
                Section {
                    categoryRows(group, types: visibleTypes(in: group))
                }
                .listSectionSpacing(12)
            }
            let hidden = hiddenCount
            if hidden > 0 {
                Section {
                    Button("Show \(hidden) Types Without Data") {
                        withAnimation { hidesEmptyTypes = false }
                    }
                }
            }
        }
    }

    @ViewBuilder private func categoryRows(
        _ group: HealthTypeDescriptor.Group, types: [HealthTypeDescriptor]
    ) -> some View {
        if !types.isEmpty {
            let expanded = !collapsed.contains(group.rawValue)
            Button { toggle(group) } label: {
                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.rawValue)
                                .fontWeight(.semibold)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 12) {
                                TypeIcon(group)
                                Text("Types: \(types.count)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                categoryDisclosure(expanded: expanded)
                            }
                        }
                    } else {
                        HStack(spacing: 12) {
                            TypeIcon(group)
                            Text(group.rawValue)
                                .fontWeight(.semibold)
                            Spacer()
                            Text("\(types.count)")
                                .font(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            categoryDisclosure(expanded: expanded)
                        }
                    }
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            .accessibilityHint(expanded ? "Hides this category's types" : "Shows this category's types")
            if expanded {
                ForEach(types) { descriptor in
                    typeRow(descriptor, showsCategory: false)
                }
            }
        }
    }

    private func categoryDisclosure(expanded: Bool) -> some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .rotationEffect(.degrees(expanded ? 90 : 0))
            .accessibilityHidden(true)
    }

    private var optionsMenu: some View {
        let all = Set(Self.groups.map(\.rawValue))
        return Menu {
            Section {
                Button("Expand All", systemImage: "rectangle.expand.vertical") {
                    withAnimation { setCollapsed([]) }
                }
                .disabled(collapsed.isEmpty)
                Button("Collapse All", systemImage: "rectangle.compress.vertical") {
                    withAnimation { setCollapsed(all) }
                }
                .disabled(collapsed.isSuperset(of: all))
            }
            Section {
                Toggle("Hide Types Without Data", systemImage: "eye.slash", isOn: $hidesEmptyTypes.animation())
                Picker("Sort By", systemImage: "arrow.up.arrow.down", selection: $sort.animation()) {
                    ForEach(ExploreSort.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.menu)
            }
        } label: {
            Label("View Options", systemImage: "ellipsis.circle")
        }
    }

    private var collapsed: Set<String> {
        Set(collapsedGroups.split(separator: ",").map(String.init))
    }

    private func setCollapsed(_ groups: Set<String>) {
        collapsedGroups = groups.sorted().joined(separator: ",")
    }

    private func toggle(_ group: HealthTypeDescriptor.Group) {
        var groups = collapsed
        if groups.remove(group.rawValue) == nil { groups.insert(group.rawValue) }
        withAnimation { setCollapsed(groups) }
    }

    /// A category's rows: filtered when asked, then in the chosen order.
    private func visibleTypes(in group: HealthTypeDescriptor.Group) -> [HealthTypeDescriptor] {
        let types = HealthTypeCatalog.all.filter { $0.group == group }
        return sorted(hidesEmptyTypes ? types.filter { !isKnownEmpty($0) } : types)
    }

    private var hiddenCount: Int {
        hidesEmptyTypes ? HealthTypeCatalog.all.filter(isKnownEmpty).count : 0
    }

    /// The row's own "muted" test: the facts are in and say there is
    /// nothing. A type whose facts could not be read is never hidden.
    private func isKnownEmpty(_ descriptor: HealthTypeDescriptor) -> Bool {
        let explore = model.explore
        guard explore.quickFactsLoaded, let facts = explore.quickFacts[descriptor.identifier] else { return false }
        return facts.latestStart == nil && explore.profiles[descriptor.identifier] == nil
    }

    private func latestSample(_ descriptor: HealthTypeDescriptor) -> Date? {
        model.explore.quickFacts[descriptor.identifier]?.latestStart
            ?? model.explore.profiles[descriptor.identifier]?.latestStart
    }

    private func sorted(_ types: [HealthTypeDescriptor]) -> [HealthTypeDescriptor] {
        switch sort {
        case .dataFirst:
            // Types with data first, in catalog order; the rest after them.
            guard model.explore.quickFactsLoaded else { return types }
            return types.filter { latestSample($0) != nil } + types.filter { latestSample($0) == nil }
        case .name:
            return types.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        case .recent:
            let dated = types.compactMap { d in latestSample(d).map { (d, $0) } }
                .sorted { $0.1 > $1.1 }
                .map(\.0)
            return dated + types.filter { latestSample($0) == nil }
        }
    }

    private var searchResults: some View {
        let matches = HealthTypeCatalog.all.filter { $0.matchesSearch(searchText) }
        return Section {
            if matches.isEmpty {
                ContentUnavailableView.search(text: searchText)
            } else {
                // Search always covers every type; only the order applies.
                ForEach(sorted(matches)) { descriptor in
                    typeRow(descriptor, showsCategory: true)
                }
            }
        }
    }

    private func typeRow(_ descriptor: HealthTypeDescriptor, showsCategory: Bool) -> some View {
        let explore = model.explore
        return NavigationLink(value: ExploreRoute.type(descriptor.identifier)) {
            ExploreTypeRow(
                descriptor: descriptor,
                profile: explore.profiles[descriptor.identifier],
                facts: explore.quickFacts[descriptor.identifier],
                factsLoaded: explore.quickFactsLoaded,
                isRunning: explore.isRunning(descriptor.identifier),
                status: model.statuses.first { $0.id == descriptor.identifier },
                showsCategory: showsCategory)
        }
    }
}

/// The order of the types inside each Explore category and in search results.
enum ExploreSort: String, CaseIterable, Identifiable {
    case dataFirst, name, recent

    var id: Self { self }

    var title: String {
        switch self {
        case .dataFirst: "Data First"
        case .name: "Name"
        case .recent: "Most Recent"
        }
    }
}

/// A type's name and how fresh it is; the rest is on its own page. Its symbol
/// has no tile, so a type never looks like the category above it.
private struct ExploreTypeRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let descriptor: HealthTypeDescriptor
    let profile: TypeProfile?
    let facts: TypeQuickFacts?
    let factsLoaded: Bool
    let isRunning: Bool
    let status: TypeSyncStatus?
    let showsCategory: Bool

    private var hasData: Bool { facts?.latestStart != nil || profile != nil }
    /// Greyed once the facts are in and say there is nothing.
    private var muted: Bool { factsLoaded && facts != nil && !hasData }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: descriptor.symbol)
                .font(.body.weight(.medium))
                .foregroundStyle(descriptor.group.color)
                .frame(width: 36)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityHidden(true)
            // The largest text sizes leave no room for both on one line.
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                VStack(alignment: .leading, spacing: 1) {
                    Text(descriptor.displayName)
                    if showsCategory {
                        Text(descriptor.group.rawValue)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                state
            }
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .opacity(muted ? 0.55 : 1)
    }

    @ViewBuilder private var state: some View {
        if isRunning {
            ProgressView().controlSize(.small)
        } else if let status, status.isPaused {
            Image(systemName: "pause.circle.fill").foregroundStyle(.orange)
                .accessibilityLabel(status.pausedUntilText ?? "Paused")
        } else if let last = facts?.latestStart ?? profile?.latestStart {
            Text(last.relativeString)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else if muted {
            Text("No data")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }
}

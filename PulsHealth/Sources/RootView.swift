import SwiftUI
import PulsHealthSync

struct RootView: View {
    private enum Tab: String, Hashable {
        case explore, export, sync, settings

        /// Debug builds accept `-PulsInitialTab <name>` so a scripted
        /// simulator run can screenshot each tab without tapping; release
        /// builds always start on Export.
        static var initial: Tab {
            #if DEBUG
            if let name = UserDefaults.standard.string(forKey: "PulsInitialTab"), let tab = Tab(rawValue: name) {
                return tab
            }
            #endif
            return .explore
        }
    }
    @State private var selection: Tab = Tab.initial
    @State private var typeActions = TypeActions()
    @State private var connectionsNavigationID = UUID()
    /// The height of the bar with unapplied changes, zero while there is none.
    @State private var pendingBarHeight: CGFloat = 0
    @State private var exportNavigationID = UUID()
    /// Up here, so that a change of language ends where it was made.
    @State private var settingsPath = NavigationPath()
    @State private var showsSetupReview = false
    /// The server page a finished setup link opens, once its sheet has closed:
    /// pushed under a closing sheet, a page can come up without its title.
    @State private var opensServerAfterReview = false
    /// Owned here rather than by SyncView so an accepted pairing link can pop
    /// whatever the Connections tab had pushed and land on its Database screen.
    @State private var syncPath: [SyncRoute] = {
        #if DEBUG
        // Open the real setup screens for repeatable simulator captures.
        if let destination = UserDefaults.standard.string(forKey: "PulsInitialServer") {
            let choice: DatabaseDestination? = switch destination {
            case "own": .own
            case "managed": .pulsHealth
            default: nil
            }
            return [.server(scan: false, choice: choice)]
        }
        #endif
        return []
    }()
    init(typeActions: TypeActions = TypeActions()) {
        _typeActions = State(initialValue: typeActions)
    }

    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    @ViewBuilder private var presentedContent: some View {
        @Bindable var model = model
        @Bindable var requests = model.dataRequests
        VStack(spacing: 0) {
            if model.subscriptions.showsGiftWelcome && !model.showsOnboarding {
                VStack(alignment: .leading, spacing: 8) {
                    Text(String(localized: "30 days of Pro, free")).font(.headline)
                    Text("Thanks for being an early PulsHealth user. No subscription required, and no automatic charge.")
                        .font(.subheadline)
                    HStack {
                        Button("View Gift") {
                            model.subscriptions.dismissGiftWelcome()
                            model.showPro()
                        }
                        Spacer()
                        Button("Dismiss") { model.subscriptions.dismissGiftWelcome() }
                    }
                    .font(.subheadline.weight(.semibold))
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.regularMaterial)
            }
            // Built anew in another language.
            tabContent.id(AppLanguageSwitch.shared.code)
        }
        .environment(typeActions)
        .sheet(item: Binding(get: { model.showsOnboarding ? nil : model.sharing.invitation }, set: { model.sharing.invitation = $0 })) { invitation in
            NavigationStack { CollectionReviewView(invitation: invitation) }.environment(model)
        }
        .onChange(of: model.sharing.invitation?.id) { _, id in if id != nil { selection = .sync } }
        .onChange(of: typeActions.destination) { _, destination in
            guard let destination else { return }
            switch destination {
            case .export:
                exportNavigationID = UUID()
                selection = .export
            case .sync:
                syncPath = [.personal]
                selection = .sync
            }
            typeActions.destination = nil
        }
        .sheet(isPresented: $model.showsPro) {
            NavigationStack { ProView(context: model.proContext) }.environment(model)
                .paywallSheetSize()
        }
        .sheet(isPresented: Binding(
            get: { model.reminders.offersMore && !model.showsOnboarding && !model.showsPro },
            set: { if !$0 { model.reminders.offersMore = false } }
        )) {
            MoreRemindersView().environment(model)
        }
        .sheet(isPresented: $requests.presented, onDismiss: { model.dataRequests.close() }) {
            NavigationStack { FulfillDataRequestView() }.environment(model)
                .paywallSheetSize()
        }
        .onChange(of: model.dataRequests.pending) { _, _ in presentDataRequest() }
        .onChange(of: model.showsOnboarding) { _, _ in presentDataRequest() }
        .alert("Request Could Not Be Opened", isPresented: Binding(
            get: { model.dataRequests.pending == nil && model.dataRequests.error != nil && !model.showsOnboarding },
            set: { if !$0 { model.dataRequests.error = nil } }
        )) { Button("OK") { model.dataRequests.error = nil } } message: {
            Text(model.dataRequests.error ?? "")
        }

    }
    var body: some View {
        @Bindable var model = model
        Group {
            #if DEBUG && targetEnvironment(simulator)
            if UserDefaults.standard.bool(forKey: "PulsPreviewSyncReview") {
                SyncReviewFixtureView()
            } else if UserDefaults.standard.bool(forKey: "PulsPreviewTypeSync") {
                TypeSyncPreview()
            } else if UserDefaults.standard.bool(forKey: "PulsPreviewRequestData") {
                RequestDataPreview()
            } else if let dates = UserDefaults.standard.string(forKey: "PulsPreviewGroupReview") {
                CollectionReviewFixtureView(hasNoEnd: dates != "date", leavesOutTheRest: dates == "friend")
            } else {
                presentedContent
            }
            #else
            presentedContent
            #endif
        }
        .task {
            presentDataRequest()
            if scenePhase == .active {
                await model.start()
                await model.subscriptions.beginForegroundVisit()
                offerSyncReviewOnReturn()
            }
        }
        .onChange(of: selection) { _, _ in
            model.reviews.cancelPending()
            typeActions.notice = nil
        }
        // Initial too: a tap on a reminder that starts the app comes before this view.
        .onChange(of: model.memberships.pageToOpen, initial: true) { _, id in
            guard let id else { return }
            syncPath = [.member(id)]; selection = .sync
            model.memberships.connectionToOpen = nil
        }
        // Initial too, as for the reminder above: this tap can start the app.
        .onChange(of: model.savedExportToOpen, initial: true) { _, id in
            guard id != nil else { return }
            exportNavigationID = UUID(); selection = .export
            model.savedExportToOpen = nil
        }
        .onChange(of: model.export.saved, initial: true) { _, saved in SavedExportShortcuts.show(saved) }
        .onChange(of: AppLanguageSwitch.shared.code) { SavedExportShortcuts.show(model.export.saved) }
        .onChange(of: model.sharing.returnToConnections, initial: true) { _, id in
            guard id != nil else { return }
            syncPath = []; connectionsNavigationID = UUID(); selection = .sync
            model.sharing.returnToConnections = nil
        }
        // Chosen in Settings or Explore: a page left open here was about another.
        .onChange(of: model.server.id) { if selection != .sync { syncPath = [] } }
        .onChange(of: model.initialSyncReviewRequested) {
            if showsSetupReview { opensServerAfterReview = true } else { openServerPage() }
        }
        .onChange(of: showsSetupReview) { _, shown in
            guard !shown, opensServerAfterReview else { return }
            opensServerAfterReview = false
            openServerPage()
        }
        .onChange(of: syncPath) { _, _ in model.reviews.cancelPending() }
        .onChange(of: model.reviews.syncReturnReady) { _, ready in
            if ready { offerSyncReviewOnReturn() }
        }
        .background { SyncReviewWatcher(offer: offerSyncReviewOnReturn) }
        // Sync users can return to any tab after days of background uploads.
        .reviewRequestOpportunity(.sync, blocked: !model.syncsSomewhere)
        // An incoming `puls://` link asks before it fills anything. While the
        // first-run flow covers this view the prompt is OnboardingView's; and
        // it waits its turn behind the server-change prompt, which can be up
        // from launch.
        .pairingLinkPrompt(canPresent: !model.showsOnboarding && model.pendingServerChange == nil)
        // A link that also says which data to send is reviewed, and applied,
        // on a screen of its own, under the same two conditions.
        .setupLinkReview(
            canPresent: !model.showsOnboarding && model.pendingServerChange == nil, isShown: $showsSetupReview)
        .oneTimeLink(canPresent: !model.showsOnboarding && model.pendingServerChange == nil)
        .memberInvitation(canPresent: !model.showsOnboarding && model.pendingServerChange == nil)
        // Accepted: take the user to the fields the link filled in, the same
        // place a scan from the Database screen would have left them.
        // ServerSettingsView collects the payload itself; nothing is applied
        // from here.
        .onChange(of: model.pairingAwaitsSyncTab) { _, waiting in
            guard waiting else { return }
            syncPath = [.server(scan: false, choice: .own)]
            selection = .sync
        }
        // Save & Apply on Settings, the Profile page, the Database screen or the
        // Connections tab's Apply bar can all raise the server/user-change prompt; show it
        // above every tab.
        .serverChangePrompt()
        // First run only: a fresh install lands here with no server and no
        // types, so the tabs have nothing to show and nothing to say about
        // where to start. `showsOnboarding` is false for every configured
        // install (see AppModel).
        .fullScreenCover(isPresented: $model.showsOnboarding) {
            OnboardingView().environment(model)
        }
    }
    private func openServerPage() {
        syncPath = [.personal]
        selection = .sync
    }
    private var tabContent: some View {
        @Bindable var model = model
        return TabView(selection: $selection) {
                NavigationSplitView {
                    ExploreView(selection: $model.exploredType)
                        .reviewRequestOpportunity(.explore, blocked: model.exploredType != nil)
                        .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 400)
                } detail: {
                    NavigationStack {
                        if case .type(let id) = model.exploredType {
                            TypePageView(identifier: id)
                        } else {
                            ContentUnavailableView(
                                "Choose a Health Type", systemImage: "heart.text.square",
                                description: Text("Select a type to explore its readings and trends."))
                        }
                    }
                    // A different type starts at its own detail root; resizing
                    // keeps this identity and any pushed analysis unchanged.
                    .id(model.exploredType)
                }
                .navigationSplitViewStyle(.balanced)
                    .safeAreaInset(edge: .bottom) { TypeActionNoticeView() }
                    .tabItem { Label("Explore", systemImage: "heart.fill") }
                    .tag(Tab.explore)
                NavigationStack { ExportView() }
                    .id(exportNavigationID)
                    .tabItem { Label("Export", systemImage: "square.and.arrow.up") }
                    .badge(model.export.draft.selectedTypeCount)
                    .tag(Tab.export)
                NavigationStack(path: $syncPath) {
                    ConnectionsView(path: $syncPath)
                        .navigationDestination(for: SyncRoute.self) { route in ConnectionRouteView(route: route, path: $syncPath) }
                }
                    .id(connectionsNavigationID)
                    // The Raw Samples and Aggregates pickers are pushed on this
                    // stack, so their bar with unapplied changes belongs to the tab, not
                    // to a screen that could be popped with edits still staged.
                    // An inset out here does not reach pushed screens, so every
                    // list gets the bar's height as a margin instead (nil keeps
                    // a list's own margin while there is no bar).
                    .contentMargins(.bottom, pendingBarHeight > 0 ? pendingBarHeight + 20 : nil, for: .scrollContent)
                    .overlay(alignment: .bottom) {
                        // The stack is there without the bar too, to report zero.
                        VStack(spacing: 0) { PendingChangesBar(isAtList: syncPath.isEmpty) }
                            .onGeometryChange(for: CGFloat.self, of: \.size.height) { pendingBarHeight = $0 }
                    }
                    .tabItem { Label("Connections", systemImage: "server.rack") }
                    .badge(model.servers.contains(where: \.hasPendingChanges) ? Text(verbatim: "•") : nil)
                    .tag(Tab.sync)
                NavigationStack(path: $settingsPath) { SettingsView() }
                    .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                    .tag(Tab.settings)
            }
    }
    private func offerSyncReviewOnReturn() {
        guard scenePhase == .active, !model.reviewRequestsBlocked,
              model.syncsSomewhere else { return }
        model.reviews.offerSyncOnReturn()
    }

    private func presentDataRequest() {
        if !model.showsOnboarding, model.dataRequests.pending != nil {
            model.reviews.cancelPending()
            model.dataRequests.presented = true
        }
    }
}

/// What a sync changes all the time, read in a view of its own: read by
/// `RootView`, it would build every tab anew with each step of a sync.
private struct SyncReviewWatcher: View {
    @Environment(AppModel.self) private var model
    let offer: () -> Void

    var body: some View {
        Color.clear
            .onChange(of: model.wakeRecords) { _, _ in offer() }
            .onChange(of: model.reviewRequestsBlocked) { _, blocked in
                if blocked { model.reviews.cancelPending() } else { offer() }
            }
            .accessibilityHidden(true)
    }
}

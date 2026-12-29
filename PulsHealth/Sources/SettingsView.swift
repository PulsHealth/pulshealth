import SwiftUI
import AuthenticationServices
import PulsHealthSync

/// Screens pushed from Settings.
enum SettingsRoute: Hashable {
    case user, benchmark, language
}

/// App-wide preferences. Sync history and recovery belong to each connection.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("settings.developerMode") private var developerMode = false
    @State private var historyPath: [SyncRoute] = []
    @State private var requestsData = false
    private var account: UserAccount { model.sharing.account }

    var body: some View {
        Form {
            if model.stateFileUnreadable { StateUnreadableNotice() }
            sections
        }
        .navigationTitle("Settings")
        .keepsLargeTitle()
        .task { await account.restore() }
        .navigationDestination(for: SyncRoute.self) { route in
            ConnectionRouteView(route: route, path: $historyPath)
        }
        .navigationDestination(isPresented: $requestsData) { RequestDataView { requestsData = false } }
        .navigationDestination(for: SettingsRoute.self) { route in
            switch route {
            case .user: UserView(account: account)
            case .benchmark: if developerMode { BenchmarkView() }
            case .language: LanguageView()
            }
        }
    }

    /// Every row looks the same, grouped by what it is for.
    @ViewBuilder private var sections: some View {
        Section {
            NavigationLink(value: SettingsRoute.user) {
                UserRow(
                    name: account.hasSession ? account.savedProfile?.name : model.config.userName,
                    email: account.hasSession ? account.savedProfile?.email : model.config.userEmail)
            }
            Button { model.showPro() } label: {
                TileRow(
                    title: model.subscriptions.complimentaryExpiresAt != nil ? String(localized: "Complimentary Pro", comment: "Pro, given for free")
                        : (model.subscriptions.hasPro ? String(localized: "PulsHealth Pro") : String(localized: "Get PulsHealth Pro")),
                    symbol: "sparkles", color: .accentColor, trailing: "chevron.forward")
            }
            .buttonStyle(.plain)
        }
        Section {
            Button { requestsData = true } label: {
                TileRow(
                    title: String(localized: "Request data", comment: "Button: ask someone else for their health data"), symbol: "person.crop.circle.badge.plus", color: .green,
                    trailing: "chevron.forward")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("settings.requestData")
            NavigationLink { ConnectionsView(path: $historyPath, history: true) } label: {
                TileRow(title: String(localized: "Connection history"), symbol: "clock.arrow.circlepath", color: .purple)
            }
            NavigationLink { ReminderSettingsView() } label: {
                TileRow(title: String(localized: "Reminders"), symbol: "bell.fill", color: .red)
            }
            NavigationLink { PerformanceSettingsView() } label: {
                TileRow(title: String(localized: "Performance"), symbol: "speedometer", color: .orange)
            }
            NavigationLink(value: SettingsRoute.language) {
                TileRow(
                    title: String(localized: "Language", comment: "The language the app is shown in"), symbol: "globe", color: .blue,
                    value: AppLanguage.ownName(of: AppLanguage.code))
            }
            .accessibilityIdentifier("settings.language")
            if developerMode {
                NavigationLink { DeveloperSettingsView() } label: {
                    TileRow(title: String(localized: "Developer tools"), symbol: "hammer.fill", color: .gray)
                }
            }
        }
        Section {
            Link(destination: URL(string: "https://pulshealth.com/docs/")!) {
                TileRow(title: String(localized: "Help"), symbol: "questionmark", color: .blue, trailing: "arrow.up.forward")
            }
            Link(destination: URL(string: "https://github.com/PulsHealth/pulshealth/issues/new/choose")!) {
                TileRow(title: String(localized: "Report a problem"), symbol: "exclamationmark.bubble.fill", color: .red, trailing: "arrow.up.forward")
            }
            Link(destination: ReviewRequests.writeReviewURL) {
                TileRow(title: String(localized: "Write a review", comment: "Opens the App Store"), symbol: "star.fill", color: .yellow, trailing: "arrow.up.forward")
            }
            Button { model.restartOnboarding() } label: {
                TileRow(title: String(localized: "Show the introduction", comment: "Button: shows the first-run pages again"), symbol: "hand.wave.fill", color: .teal)
            }
            .buttonStyle(.plain)
            .disabled(model.isSettingUpInitialSync)
        }
        Section {
            Link(destination: URL(string: "https://pulshealth.com/privacy")!) {
                TileRow(title: String(localized: "Privacy", comment: "Link to the privacy policy"), symbol: "hand.raised.fill", color: .green, trailing: "arrow.up.forward")
            }
            Link(destination: URL(string: "https://github.com/PulsHealth/pulshealth")!) {
                TileRow(title: String(localized: "Source code"), symbol: "chevron.left.forwardslash.chevron.right", color: .indigo, trailing: "arrow.up.forward")
            }
        } footer: {
            VersionFooter()
        }
    }
}

/// The version, under the last group. Seven taps turn on developer mode.
private struct VersionFooter: View {
    @AppStorage("settings.developerMode") private var developerMode = false
    @State private var confirmDeveloperMode = false

    var body: some View {
        Text(verbatim: "PulsHealth \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
            .font(.footnote)
            .frame(maxWidth: .infinity)
            .padding(.top, 12)
            .contentShape(Rectangle())
            .onTapGesture(count: 7) { if !developerMode { confirmDeveloperMode = true } }
            .alert("Enable Developer Mode?", isPresented: $confirmDeveloperMode) {
                Button("Enable") { developerMode = true }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Show Developer tools in Settings.")
            }
    }
}

private struct DeveloperSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("settings.developerMode") private var developerMode = false
    @State private var validatingAggregates = false
    @State private var aggregateValidationFailures: Int?
    #if DEBUG
    @AppStorage(SubscriptionStore.testProKey) private var testsPro = false
    #endif

    var body: some View {
        Form {
            if developerMode { developerSection }
            #if DEBUG
            Section {
                Toggle("Pro in this test build", isOn: $testsPro)
                    .onChange(of: testsPro) { Task { await model.subscriptions.refreshEntitlements() } }
            }
            #endif
        }
        .navigationTitle("Developer tools")
    }
    private var developerSection: some View {
        Section("Developer") {
            NavigationLink("Run Throughput Benchmark", value: SettingsRoute.benchmark)
            Button {
                runAggregateValidation()
            } label: {
                HStack {
                    Text("Validate Aggregate Functions")
                    Spacer()
                    if validatingAggregates {
                        ProgressView()
                    } else if let failures = aggregateValidationFailures {
                        // Each failure is logged under Connections → Activity.
                        if failures == 0 {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                                .accessibilityLabel("All passed")
                        } else {
                            Text("\(failures) failed", comment: "How many checks of the developer tools failed").foregroundStyle(.red)
                        }
                    }
                }
            }
            .disabled(validatingAggregates)
            Button("Disable Developer Mode") {
                developerMode = false
                dismiss()
            }
                .disabled(validatingAggregates)
        }
    }

    private func runAggregateValidation() {
        guard developerMode, !validatingAggregates else { return }
        validatingAggregates = true
        aggregateValidationFailures = nil
        Task {
            let failures = await model.engine.validateAggregateFunctionMatrix()
            for failure in failures {
                await model.engine.eventLog.log(.error, failure)
            }
            aggregateValidationFailures = failures.count
            validatingAggregates = false
        }
    }
}


private struct PerformanceSettingsView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        Form {
            ServerPicker()
            // Not sync-only: the on-device export and the benchmark run the
            // same sweep with these values.
            Section {
                Stepper(value: $model.config.maxConcurrentTypes, in: 1...8) {
                    LabeledContent("Concurrent types", value: model.config.maxConcurrentTypes.shown())
                }
                Picker("Batch size", selection: $model.config.batchSize) {
                    ForEach([250, 500, 1_000, 2_000, 5_000], id: \.self) {
                        Text($0.shown()).tag($0)
                    }
                }
            }

            // Only while there is something to apply: the draft holds edits
            // from this screen and the Profile page until this or another
            // Save & Apply commits them.
            if model.isSettingUpInitialSync {
                Section {
                    Text("Finish setting up your server on the Connections tab. Apply there starts the first sync with your selected types and history.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if model.hasPendingSettingsChanges {
                Section {
                    Button {
                        Task { await model.applyConfiguration() }
                    } label: {
                        Text("Save & Apply")
                            .frame(maxWidth: .infinity)
                    }
                    .filledButtonStyle()
                    .controlSize(.large)
                    .disabled(model.isSettingUpInitialSync)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 4, trailing: 0))
                    .listRowSeparator(.hidden)
                }
            }

        }
        .navigationTitle("Performance")
    }
}

/// Which server a screen's settings are for. Only there once there is a choice.
struct ServerPicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let servers = model.servers.filter { $0.isConnected || $0.isSettingUpInitialSync }
        if servers.count > 1 {
            Section {
                Picker("Server", selection: Binding(
                    get: { model.server.id },
                    set: { id in servers.first { $0.id == id }.map(model.select) }
                )) {
                    ForEach(servers) { Text($0.name).tag($0.id) }
                }
            }
        }
    }
}

/// Opened from a server's own page, never from app-wide Settings.
struct ConnectionSyncSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmResetAll = false
    @State private var confirmBackfill = false
    private var syncStartDate: Binding<Date> {
        Binding {
            model.subscriptions.hasPro ? model.config.startDate
                : max(model.config.startDate, SyncAccessPolicy.free.earliestDate() ?? model.config.startDate)
        } set: { model.setSyncStartDate($0) }
    }

    var body: some View {
        Form {
            Section {
                DatePicker(
                    // "Sync", not "Export": the Export tab has its own time
                    // range, and this date is not it.
                    "Sync data from",
                    selection: syncStartDate,
                    in: ...Date(),
                    displayedComponents: .date
                )
                Button {
                    confirmBackfill = true
                } label: {
                    HStack {
                        Text("Send History Now")
                        // Progress and ETA are the server page's status card;
                        // this only says why the button is disabled.
                        if model.backfillActive {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                // Not under a running export: the two are the same sweep
                // over the same HealthKit store (AppModel.exportBlockedByBackfill
                // is this rule from the other side).
                .disabled(!model.configured || model.backfillActive || model.export.isRunning)
                Button("Send Everything Again", role: .destructive) { confirmResetAll = true }
                    .disabled(model.anySyncActive)
            }
            if model.hasPendingSettingsChanges {
                Section {
                    Button("Save & Apply") { Task { await model.applyConfiguration() } }
                        .disabled(model.isSettingUpInitialSync || model.anySyncActive)
                }
            }
            Section {
                Link("Health Access", destination: URL(string: UIApplication.openSettingsURLString)!)
            }
        }
        .navigationTitle("Sync settings")
        .keepsLargeTitle()
        .alert("Send everything again?", isPresented: $confirmResetAll) {
            Button("Send Again", role: .destructive) {
                Task { await model.resetAll() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Sends every synced type again from the start date. Your server skips what it already has.")
        }
        .alert("Send your history now?", isPresented: $confirmBackfill) {
            Button("Send Now") {
                Task {
                    // A changed user ID is asked about first, and is then a
                    // connection of its own with its own first sync.
                    let server = model.server
                    if await server.applyConfiguration() { await server.startBackfill() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Sends \(model.config.enabledTypes.count) data types, starting \(model.config.startDate.shown(date: .abbreviated, time: .omitted)).")
        }
    }
}

/// The row that opens the Profile page, in the style of iOS Settings' own
/// account row: initials on an accent circle (a person glyph until there is a
/// name), the name, and the e-mail under it when there is one.
private struct UserRow: View {
    let name: String?
    let email: String?

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(Color.accentColor.gradient)
                if let initials {
                    Text(initials)
                        .font(.headline)
                } else {
                    Image(systemName: "person.fill")
                        .font(.title3)
                }
            }
            .foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Your profile", comment: "In place of a name, until there is one"))
                    .font(.headline)
                if let email, !email.isEmpty {
                    Text(email)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
        // In line with the separators under the smaller tiles below.
        .alignmentGuide(.listRowSeparatorLeading) { _ in 28 + 14 }
    }

    private var initials: String? {
        guard let name, !name.isEmpty,
              let components = PersonNameComponentsFormatter().personNameComponents(from: name)
        else { return nil }
        let formatter = PersonNameComponentsFormatter()
        formatter.locale = AppLanguage.locale
        formatter.style = .abbreviated
        let initials = formatter.string(from: components)
        return initials.isEmpty ? nil : initials
    }
}

/// Icon + one-liner for a `ConnectionTestResult`, plus the advertised feature
/// list on success so it is visible why (say) reconciliation is offered or not.
/// Shown by `ServerSettingsView`, under Test Connection.
struct ConnectionTestResultRow: View {
    let result: ConnectionTestResult

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(result.message)
                if case .ok(let capabilities) = result, !capabilities.features.isEmpty {
                    Text("Features: \(capabilities.features.sorted().joinedByCommas)", comment: "%@ is a list of technical names the server gave")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
        } icon: {
            Image(systemName: symbol).foregroundStyle(color)
        }
    }

    private var symbol: String {
        switch result {
        case .ok: "checkmark.circle.fill"
        case .okNoCapabilities: "checkmark.circle"
        case .tokenRejected: "lock.slash"
        case .userMismatch: "person.crop.circle.badge.exclamationmark"
        case .unsupportedProtocol: "exclamationmark.triangle.fill"
        case .unreachable: "wifi.exclamationmark"
        case .serverError: "exclamationmark.octagon.fill"
        }
    }

    private var color: Color {
        switch result {
        case .ok, .okNoCapabilities: .green
        case .unsupportedProtocol: .orange
        case .tokenRejected, .userMismatch, .unreachable, .serverError: .red
        }
    }
}

/// Raised when Save & Apply, from Settings, the Profile page or the Connections
/// tab's Apply bar, would send as a different user than the connection does. That
/// is one more connection, never a change to the one there is.
/// Attached at the root so it appears whichever tab the apply came from.
struct ServerChangePrompt: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.alert(
            model.pendingServerChange?.serverChanged == false
                ? "Add a connection for this user?" : "Add this server?",
            isPresented: Binding(
                get: { model.pendingServerChange != nil },
                // An alert only closes through its buttons, and each of them
                // clears the pending change itself; the binding's own
                // dismissal must not race ahead and cancel the choice.
                set: { _ in }
            )
        ) {
            Button("Add") { model.confirmServerChange() }
            Button("Cancel", role: .cancel) { model.cancelServerChange() }
        } message: {
            Text(Self.message(for: model.pendingServerChange))
        }
    }

    static func message(for change: ServerIdentityChange?) -> String {
        guard let change else { return "" }
        // In brackets: the server and user, before and after.
        if change.serverChanged {
            return change.userChanged
                ? String(localized: "The server and user ID changed (\(change.summary)). It becomes a connection of its own, with its own history. What you have now stays as it is.", comment: "%@ says what it was and what it is now")
                : String(localized: "The server changed (\(change.summary)). It becomes a connection of its own, with its own history. What you have now stays as it is.", comment: "%@ says what it was and what it is now")
        }
        return [
            String(localized: "The user ID changed (\(change.summary)). It becomes a connection of its own, with its own history. What you have now stays as it is.", comment: "%@ says what it was and what it is now"),
            PairingConfirmation.storedOnce,
        ].joined(separator: " ")
    }
}

extension View {
    func serverChangePrompt() -> some View { modifier(ServerChangePrompt()) }
}

/// Edits the active user's identity (name/email/dob/sex). Every field starts
/// unset — nothing about the person is assumed — and each may be left that way.
/// Who the person is comes first, the optional PulsHealth account second.
/// The user ID lives under Advanced: it is stable across reinstalls and only
/// needs changing when several people share one server. Saving pushes the
/// configuration to the engine so the next batch syncs as this user and
/// updates the server's `users` row; a changed ID becomes one more connection
/// (`ServerChangePrompt`).
struct UserView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var account = UserAccount()
    @State private var signingIn = false
    @State private var currentPassword = ""
    @State private var userIDText = ""
    @State private var userIDLoaded = false
    /// The account took an edit that a running sync kept from this iPhone's
    /// applied profile; Save stays on so it can be sent again.
    @State private var syncProfileIsBehind = false

    init(account: UserAccount = UserAccount()) {
        _account = State(initialValue: account)
    }

    private var signedIn: Bool { account.hasSession }
    private var userIDValid: Bool { signedIn || AppModel.normalizedUserID(userIDText) != nil }
    private var name: Binding<String> {
        Binding(get: { signedIn ? account.profile?.name ?? "" : model.config.userName ?? "" }, set: {
            if signedIn { account.profile?.name = $0.isEmpty ? nil : $0 }
            else { model.config.userName = $0.isEmpty ? nil : $0 }
        })
    }
    private var email: Binding<String> {
        Binding(get: { signedIn ? account.profile?.email ?? "" : model.config.userEmail ?? "" }, set: {
            if signedIn { account.profile?.email = $0 }
            else { model.config.userEmail = $0.isEmpty ? nil : $0 }
        })
    }
    private var dateOfBirth: Binding<Date?> {
        Binding(get: { signedIn ? account.profile?.dateOfBirth : model.config.userDateOfBirth }, set: {
            if signedIn { account.profile?.dateOfBirth = $0 }
            else { model.config.userDateOfBirth = $0 }
        })
    }
    private var biologicalSex: Binding<String?> {
        Binding(get: { signedIn ? account.profile?.biologicalSex : model.config.userBiologicalSex }, set: {
            if signedIn { account.profile?.biologicalSex = $0 }
            else { model.config.userBiologicalSex = $0 }
        })
    }

    private var emailChanged: Bool {
        account.profile?.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != account.savedProfile?.email
    }
    /// Whether there is an edit to save, in the account or on this iPhone.
    private var canSave: Bool {
        guard !model.isSettingUpInitialSync, !account.busy, !signingIn else { return false }
        if signedIn {
            return account.profile != nil && (account.profile != account.savedProfile || syncProfileIsBehind)
        }
        return userIDValid && model.hasPendingSettingsChanges
    }

    var body: some View {
        Form {
            // A PulsHealth account has one profile; every other server its own.
            if !signedIn { ServerPicker() }
            detailsSection
            accountSection
            Section {
                DisclosureGroup("Advanced") {
                    userIDRows
                    // Signed in or not (App Review 5.1.1(v)).
                    Link("Delete account", destination: PulsHealthDatabase.deleteAccountURL)
                }
            }
            .disabled(account.busy)
        }
        .navigationTitle("Profile").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { Task { await save() } }
                    .disabled(!canSave)
            }
        }
        .onChange(of: model.server.id) { userIDText = model.config.userID }
        .task {
            guard !userIDLoaded else { return }
            userIDLoaded = true
            userIDText = model.config.userID
            await account.restore()
        }
    }

    private var detailsSection: some View {
        Section {
            LabeledContent("Name") {
                TextField("Optional", text: name)
                    .textContentType(.name)
                    .multilineTextAlignment(.trailing)
            }
            LabeledContent("Email") {
                TextField(signedIn ? "Required" : "Optional", text: email)
                    .textContentType(.emailAddress).keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .multilineTextAlignment(.trailing)
            }
            if signedIn, account.profile != nil, emailChanged {
                // The server asks for it before it changes a sign-in email.
                SecureField("Current password", text: $currentPassword).textContentType(.password)
            }
            if let dob = dateOfBirth.wrappedValue {
                DatePicker("Date of birth", selection: Binding(
                    get: { dateOfBirth.wrappedValue ?? dob },
                    set: { dateOfBirth.wrappedValue = $0 }
                ), in: ...Date(), displayedComponents: .date)
                .environment(\.timeZone, birthdayZone)
            } else {
                LabeledContent("Date of birth") {
                    Button("Add") {
                        var calendar = Calendar(identifier: .gregorian)
                        calendar.timeZone = birthdayZone
                        dateOfBirth.wrappedValue = calendar.startOfDay(
                            for: calendar.date(byAdding: .year, value: -30, to: Date()) ?? Date())
                    }
                }
            }
            Picker("Biological sex", selection: biologicalSex) {
                Text("Not set", comment: "No biological sex chosen").tag(String?.none)
                Text("Female", comment: "Biological sex").tag(String?.some("female"))
                Text("Male", comment: "Biological sex").tag(String?.some("male"))
                Text("Other", comment: "Biological sex").tag(String?.some("other"))
            }
        }
        .disabled(account.busy || (signedIn && account.profile == nil))
    }

    /// The account keeps a birthday as a UTC day.
    private var birthdayZone: TimeZone { signedIn ? TimeZone(secondsFromGMT: 0)! : .current }

    private var accountSection: some View {
        Section("PulsHealth account") {
            if signedIn {
                LabeledContent("Signed in", value: account.savedProfile?.email ?? "")
                if account.profile == nil {
                    Button("Reload Account") { Task { await account.restore() } }
                }
            }
            if let problem = account.problem {
                Text(problem).font(.subheadline).foregroundStyle(.red)
            }
            if signedIn {
                Button("Sign Out", role: .destructive) {
                    currentPassword = ""
                    Task { await account.signOut() }
                }
            } else {
                Button { signIn() } label: {
                    HStack {
                        Text("Sign In")
                        Spacer()
                        if account.busy || signingIn { ProgressView() }
                    }
                }
            }
        }
        .disabled(account.busy || signingIn)
    }

    @ViewBuilder private var userIDRows: some View {
        if signedIn {
            if let userID = account.profile?.userID {
                LabeledContent("User ID") { Text(userID).font(.footnote.monospaced()).textSelection(.enabled) }
            }
        } else {
            TextField("User ID (UUID)", text: $userIDText)
                .font(.footnote.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled()
                .onChange(of: userIDText) { _, text in
                    if let normalized = AppModel.normalizedUserID(text) { model.config.userID = normalized }
                }
            if !userIDValid { Text("Not a valid UUID.").font(.subheadline).foregroundStyle(.red) }
            Button("Generate New ID") { userIDText = UUID().uuidString.lowercased() }
        }
    }

    private func save() async {
        guard signedIn else {
            if await model.applyConfiguration() { dismiss() }
            return
        }
        guard await account.save(currentPassword: currentPassword) else { return }
        currentPassword = ""
        // Keep the profile sent with this account's data consistent with the edit.
        // A different server or user retains its separate local identity.
        if let profile = account.savedProfile {
            guard await model.updateAppliedAccountProfile(profile) else {
                syncProfileIsBehind = true
                account.problem = String(localized: "Your account was saved. Wait for the current sync to finish, then save again to update this iPhone’s sync profile.")
                return
            }
        }
        syncProfileIsBehind = false
        dismiss()
    }

    private func signIn() {
        guard !signingIn else { return }
        signingIn = true
        account.problem = nil
        let attempt = UserAccount.SignIn()
        Task {
            defer { signingIn = false }
            do {
                let callback = try await webAuthenticationSession.authenticate(
                    using: attempt.url, callbackURLScheme: PulsHealthDatabase.callbackScheme,
                    preferredBrowserSession: .shared)
                await account.finishSignIn(callback, attempt: attempt)
            } catch {
                if case .cancelled = PulsHealthDatabase.outcome(ofError: error) { return }
                account.problem = String(localized: "Sign-in did not finish. Try again.")
            }
        }
    }
}

import Foundation
import Observation
import PulsHealthSync
import UIKit

/// PulsHealth Share: the connections to businesses, and nothing else. The
/// screens it has in common with PulsHealth find what they need here under the
/// same names.
@MainActor @Observable
final class AppModel {
    let memberships: MembershipModel
    let reminders: ReminderModel
    /// Which connection is on screen. Nearly everyone has one.
    var selectedID: UUID? {
        didSet { defaults.set(selectedID?.uuidString, forKey: Key.selected) }
    }
    /// Why a link or a code could not be opened.
    var linkProblem: String?
    /// The page to choose the app's language on.
    var showsLanguage = false
    /// False until the saved connections were read, so that nobody who joined
    /// sees the welcome screen first.
    private(set) var isReady = false

    @ObservationIgnored let scheduler: BackgroundSyncScheduler
    /// Asks iOS for Health access and syncs nothing: each connection has an
    /// engine of its own.
    @ObservationIgnored private let access: HealthSyncEngine
    @ObservationIgnored private let news: InboxNews
    @ObservationIgnored private let defaults: UserDefaults

    private enum Key { static let selected = "selectedConnection" }

    init(
        memberships: MembershipModel = MembershipModel(receivesInbox: true),
        reminders: ReminderModel? = nil,
        news: InboxNews? = nil,
        directory: URL = .applicationSupportDirectory.appending(path: "HealthAccess", directoryHint: .isDirectory),
        defaults: UserDefaults = .standard
    ) {
        self.memberships = memberships
        self.reminders = reminders ?? ReminderModel(center: SystemReminderCenter(), defaults: defaults)
        self.news = news ?? InboxNews(center: SystemNewsCenter(), defaults: defaults)
        self.defaults = defaults
        selectedID = defaults.string(forKey: Key.selected).flatMap(UUID.init(uuidString:))
        let access = HealthSyncEngine(
            store: SyncStateStore(directory: directory, tokenStore: InMemoryTokenStore()),
            eventLog: SyncEventLog(directory: directory), wakeLog: WakeLog(directory: directory))
        self.access = access
        scheduler = BackgroundSyncScheduler(engine: access, alsoCatchUp: { await memberships.catchUpInBackground($0) })
        memberships.runLong = Self.longRun(with: scheduler)
        // No servers of the person's own in this app.
        self.reminders.update(servers: [])
        memberships.onChange = { [weak self] in self?.connectionsChanged() }
        AppLanguageSwitch.shared.onChange = { [weak self] in self?.connectionsChanged() }
    }

    func start() async {
        await memberships.start()
        isReady = true
    }

    /// The one on screen: the one chosen, or the first that still goes on.
    var connection: MemberRecord? {
        memberships.connections.first { $0.id == selectedID }
            ?? memberships.connections.first { !$0.isOver } ?? memberships.connections.first
    }

    private func connectionsChanged() {
        let connections = memberships.connections
        reminders.update(memberships: connections.compactMap {
            ReminderSource.membership($0, isOverPlan: $0.isOverPlan(sharingPolicy))
        })
        news.update(connections, isActive: UIApplication.shared.applicationState == .active)
    }

    // MARK: - Shortcuts

    func shortcutConnections() async -> [ShortcutConnection] {
        await start()
        return await memberships.shortcutConnections(policy: sharingPolicy)
    }

    func canReadHealth() async -> Bool { await access.isHealthDataAccessible() }
    func syncForShortcut(_ ids: [String]) async { await memberships.syncForShortcut(ids) }
    func pauseForShortcut(_ id: String) async { await memberships.pauseForShortcut(id) }

    func ensureBackgroundCatchUp() async {
        guard memberships.isSharing else { return }
        await scheduler.ensureScheduled()
    }

    // MARK: - Joining

    func open(_ url: URL) async {
        do {
            guard let link = try MemberLink.parse(url.absoluteString, trusts: MembershipModel.trusts) else { return }
            await open(link)
        } catch { linkProblem = error.localizedDescription }
    }

    func open(_ link: MemberLink) async {
        // A link can start the app, and whoever joined already is led there.
        await start()
        memberships.open(link)
    }

    /// The last Continue of an invitation (`MembershipModel.join`).
    func joinBusiness(as knownAs: String, email: String?) async {
        let joined = await memberships.join(as: knownAs, email: email) { [weak self] in await self?.requestHealthAccess($0) }
        guard joined else { return }
        await ensureBackgroundCatchUp()
    }

    /// iOS's own question, for what the person just agreed to. It asks about
    /// each type once, ever; the Health guide covers a No.
    private func requestHealthAccess(_ selection: ExportSelection) async {
        #if DEBUG && targetEnvironment(simulator)
        // The sheet would end a UI test's way through the screens.
        if PreviewBusiness.isInUse, !UserDefaults.standard.bool(forKey: "PulsPreviewHealth") { return }
        #endif
        let types = selection.readAuthorizationIdentifiers.sorted()
        let routes = selection.includeWorkoutRoutes
        guard !types.isEmpty, await access.authorizationNeeded(for: types, includeRoutes: routes) else { return }
        // Whatever the answer, joining goes on: a No shows as nothing arriving.
        _ = try? await access.requestAuthorization(for: types, includeRoutes: routes)
    }

    // MARK: - What a business sends

    /// Says yes to some of what a request asks for, or no with none of it.
    func answer(_ request: MemberInbox.Request, selection: [String], for record: MemberRecord) async -> Bool {
        if !selection.isEmpty {
            await requestHealthAccess(record.setup(adding: selection).exportSelection)
        }
        await memberships.answer(request, selection: selection, in: record.id)
        return memberships.problem == nil
    }

    /// An answer tapped on a notification, which may have started the app.
    func answer(_ option: String, info: [String: String]) async {
        await start()
        guard let record = memberships.connections.first(where: { $0.id.uuidString == info["membership"] }), !record.isOver,
              let survey = record.inbox?.surveys.first(where: { $0.id == info["survey"] }), let round = info["round"],
              // Not over an answer given in the app meanwhile, which may say more.
              !record.hasAnswered(survey.id, round: round), let answers = survey.quickAnswer(option) else { return }
        let about = info["about"].flatMap { try? JSONDecoder().decode(SurveyOccasion.self, from: Data($0.utf8)) }
        await BackgroundExecution.run("\(AppName.current) answer") {
            await self.memberships.send(
                SurveyAnswers(survey, round: round, about: about, person: record.knownAs, answers: answers), in: record.id)
        }
    }
}

import PulsHealthSync
import SwiftUI
import UserNotifications

/// Two tabs: what the business sent, and whether the data arrives.
struct HomeView: View {
    enum Page { case inbox, sharing }

    @Environment(AppModel.self) private var model
    let record: MemberRecord
    let hasTried: Bool
    @State private var page: Page

    /// Only for what the person can fix.
    private var needsAttention: Bool {
        [.silent, .nothing, .stuck, .overLimit].contains(StatusCard.status(
            record, isSyncing: model.memberships.syncing.contains(record.id), hasTried: hasTried, policy: model.sharingPolicy))
    }

    init(record: MemberRecord, hasTried: Bool) {
        self.record = record
        self.hasTried = hasTried
        // Someone who just joined, or has nothing new, looks for the status.
        _page = State(initialValue: record.newInInbox > 0 ? .inbox : .sharing)
    }

    var body: some View {
        TabView(selection: $page) {
            NavigationStack { InboxView(record: record) }
                .tabItem { Label(String(localized: "Inbox", comment: "A tab: messages and surveys. Short."), systemImage: "tray") }
                .badge(record.newInInbox)
                .tag(Page.inbox)
            NavigationStack { SharingView(record: record, hasTried: hasTried) }
                .tabItem { Label(String(localized: "Sharing", comment: "A tab: whether the data arrives. Short."), systemImage: "heart.text.square") }
                // Seen from the inbox too, when something is wrong.
                .badge(needsAttention ? Text(verbatim: "!") : nil)
                .tag(Page.sharing)
        }
    }
}

extension MemberRecord {
    /// What waits for the person: surveys, a request and unread messages.
    var newInInbox: Int { openRounds().count + (openRequest == nil ? 0 : 1) + unreadMessages.count }
}

struct InboxView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    let record: MemberRecord
    @State private var answering: Answering?
    /// Answered with one tap since the page opened. They stay in place, for
    /// whoever wants to add something.
    @State private var tapped: [Tapped] = []
    /// New when the page opened. Seeing them is what marks them read.
    @State private var new: Set<String> = []

    private struct Tapped { var round: SurveyRound; var option: String }
    private struct Answering: Identifiable {
        var round: SurveyRound
        var chosen: String?
        var id: String { round.id }
    }

    private var rounds: [SurveyRound] {
        let open = record.openRounds()
        return tapped.map(\.round).filter { round in !open.contains { $0.id == round.id } } + open
    }

    var body: some View {
        let hasMore = !record.openRounds().isEmpty || record.openRequest != nil
        let rounds = rounds, logs = record.logCards, request = record.openRequest
        List {
            ForEach(rounds) { round in
                Section { card(round) } header: {
                    if round.id == rounds.first?.id { Text(hasMore ? "To do" : "Answered", comment: "Above surveys and requests") }
                }
            }
            if let request {
                Section {
                    NavigationLink { RequestView(record: record, request: request) } label: { RequestLabel(request: request) }
                } header: {
                    if rounds.isEmpty { Text("To do", comment: "Above surveys and requests") }
                }
            }
            if !logs.isEmpty {
                Section("Log anytime") {
                    ForEach(logs) { survey in
                        Button { answering = Answering(round: SurveyRound(logging: survey)) } label: {
                            HStack {
                                Text(verbatim: survey.title).foregroundStyle(Color.primary)
                                Spacer()
                                Image(systemName: "plus.circle.fill").font(.title3)
                            }
                        }
                        .accessibilityIdentifier("log.\(survey.id)")
                    }
                }
            }
            if !record.isOver, !record.invitation.isOnce { NotificationsOff() }
            ForEach(record.messages) { message in
                Section {
                    MessageRow(message: message, isNew: new.contains(message.id)).textSelection(.enabled)
                } header: {
                    if message.id == record.messages.first?.id { Text("Messages") }
                }
            }
            if !record.doneRounds.isEmpty {
                Section {
                    NavigationLink { AnsweredSurveysView(record: record) } label: {
                        Label("Answered surveys", systemImage: "checklist")
                    }
                }
            }
        }
        .listSectionSpacing(.compact)
        .overlay {
            if rounds.isEmpty, logs.isEmpty, request == nil, record.messages.isEmpty, record.doneRounds.isEmpty {
                ContentUnavailableView(
                    "Nothing here yet", systemImage: "tray",
                    description: Text("Messages and surveys from \(record.business) show up here.", comment: "%@ is the name of a business"))
            }
        }
        .navigationTitle("Inbox")
        .keepsLargeTitle()
        .toolbar { ToolbarItem(placement: .primaryAction) { MoreMenu(record: record) } }
        .refreshable { model.memberships.sync(record.id) }
        .sheet(item: $answering) { answering in
            SurveyView(record: record, round: answering.round, chosen: answering.chosen) {
                tapped.removeAll { $0.round.id == answering.round.id }
            }
        }
        // Not in the background, where nobody sees what arrives.
        .task(id: scenePhase == .active ? record.messages.first?.id : nil) {
            guard scenePhase == .active, !record.unreadMessages.isEmpty else { return }
            new.formUnion(record.unreadMessages.map(\.id))
            await model.memberships.markMessagesRead(record.id)
        }
    }

    @ViewBuilder private func card(_ round: SurveyRound) -> some View {
        if let options = round.survey.quickOptions {
            let chosen = tapped.first { $0.round.id == round.id }?.option
            QuickSurveyCard(round: round, options: options, chosen: chosen) { option in
                guard let answers = round.survey.quickAnswer(option) else { return }
                tapped.append(Tapped(round: round, option: option))
                Task {
                    await model.memberships.send(
                        SurveyAnswers(round, person: record.knownAs, answers: answers), in: record.id)
                }
            } addDetails: { answering = Answering(round: round, chosen: chosen) }
        } else {
            SurveyCard(round: round) { answering = Answering(round: round) }
        }
    }
}

/// For whoever said no while joining: a question that arrives quietly never
/// reaches the lock screen. Shows nothing once notifications are on, or while
/// iOS has not said yet.
struct NotificationsOff: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.reminders.status {
        case .provisional:
            Section { Button { Task { await model.reminders.allowAlerts() } } label: { label } }
        case .denied:
            // iOS asks once. After that only its Settings can change it.
            Section { Link(destination: URL(string: UIApplication.openNotificationSettingsURLString)!) { label } }
        default: EmptyView()
        }
    }

    private var label: some View {
        Label("Turn On Notifications", systemImage: "bell.badge").accessibilityIdentifier("inbox.notifications")
    }
}

struct SharingView: View {
    @Environment(AppModel.self) private var model
    let record: MemberRecord
    let hasTried: Bool

    var body: some View {
        MemberConnectionView(id: record.id, title: String(localized: "Sharing", comment: "A tab: whether the data arrives. Short."), top: AnyView(Group {
            who
            Section {
                StatusCard(
                    record: record, isSyncing: model.memberships.syncing.contains(record.id), hasTried: hasTried)
            }
        }))
        .toolbar { ToolbarItem(placement: .primaryAction) { MoreMenu(record: record) } }
    }

    private var who: some View {
        Section {
            HStack(spacing: 12) {
                MemberLogo(business: record.invitation.business)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: record.business).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                    if record.invitation.business.verified {
                        Text("\(Image(systemName: "checkmark.seal.fill")) Verified", comment: "%@ is a check mark; a business or study that PulsHealth checked").font(.footnote).foregroundStyle(.tint)
                            .accessibilityLabel("Verified")
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 4, trailing: 4))
        }
    }
}

/// Out of the way: hardly anyone shares with two.
struct MoreMenu: View {
    @Environment(AppModel.self) private var model
    let record: MemberRecord
    @State private var isAddingAnother = false

    var body: some View {
        Menu {
            if model.memberships.connections.count > 1 {
                Picker(String(localized: "Show", comment: "Followed by the names of businesses, to choose which one is on screen"), selection: Binding(get: { record.id }, set: { model.selectedID = $0 })) {
                    ForEach(model.memberships.connections) { Text(verbatim: $0.business).tag($0.id) }
                }
            }
            Button("Enter Another Code", systemImage: "plus") { isAddingAnother = true }
            Link(destination: URL(string: "https://pulshealth.com/privacy")!) { Label("Privacy Policy", systemImage: "hand.raised") }
            Button { model.showsLanguage = true } label: {
                Label(String(localized: "Language", comment: "The language the app is shown in"), systemImage: "globe")
            }
            .accessibilityIdentifier("more.language")
        } label: {
            Image(systemName: "ellipsis.circle").accessibilityLabel("More")
        }
        .sheet(isPresented: $isAddingAnother) { AnotherCodeView() }
    }
}

/// Whether the data arrives, in one sentence and one color.
struct StatusCard: View {
    @Environment(AppModel.self) private var model
    let record: MemberRecord
    let isSyncing: Bool
    let hasTried: Bool

    enum Status: Equatable {
        case arriving, sending, unapproved, paused, pausedByBusiness, overLimit, serverDown, silent, nothing, stuck, waiting, sent, ended
    }

    static func status(_ record: MemberRecord, isSyncing: Bool, hasTried: Bool, policy: SyncAccessPolicy) -> Status {
        if record.isOver { return record.invitation.isOnce && record.hasCaughtUp ? .sent : .ended }
        if record.isPausedByPerson { return .paused }
        if record.isPausedByBusiness { return .pausedByBusiness }
        if record.isWaiting { return .unapproved }
        if record.isOverPlan(policy) { return .overLimit }
        if record.serverError != nil { return .serverDown }
        if !record.silent.isEmpty { return .silent }
        if isSyncing, !record.hasCaughtUp { return .sending }
        if record.foundNothing { return .nothing }
        if record.lastSent != nil { return .arriving }
        // A No on Health's second page, or no internet: it ended with nothing sent.
        return hasTried && !isSyncing ? .stuck : .waiting
    }

    private var status: Status { Self.status(record, isSyncing: isSyncing, hasTried: hasTried, policy: model.sharingPolicy) }

    var body: some View {
        VStack(spacing: 12) {
            icon
            VStack(spacing: 4) {
                Text(title).font(.title3.weight(.bold))
                if let detail { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("home.status")
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .listRowSeparator(.hidden)
        if [.silent, .nothing, .stuck].contains(status) {
            NavigationLink("How to fix it") { MemberAccessGuide(id: record.id) }.accessibilityIdentifier("home.fix")
        }
    }

    @ViewBuilder private var icon: some View {
        if status == .sending || status == .waiting {
            ProgressView().controlSize(.large).frame(width: 64, height: 64)
        } else {
            Image(systemName: symbol.name)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(symbol.color)
                .frame(width: 64, height: 64)
                .background(symbol.color.opacity(0.16), in: .circle)
                .accessibilityHidden(true)
        }
    }

    private var symbol: (name: String, color: Color) {
        switch status {
        case .arriving, .sent: ("checkmark", .green)
        case .paused, .pausedByBusiness: ("pause.fill", .secondary)
        case .unapproved: ("clock.fill", .secondary)
        case .ended: ("stop.fill", .secondary)
        default: ("exclamationmark", .orange)
        }
    }

    private var title: String {
        switch status {
        case .arriving: String(localized: "Your data is arriving")
        case .sending, .waiting: String(localized: "Sending your data")
        case .unapproved: String(localized: "Waiting for \(record.business)", comment: "%@ is the name of a business that has to approve the person")
        case .paused: String(localized: "You paused sharing")
        case .pausedByBusiness: String(localized: "\(record.business) paused this", comment: "%@ is the name of a business")
        case .overLimit: String(localized: "Nothing is being sent")
        case .serverDown: String(localized: "\(record.business) can’t receive data right now", comment: "%@ is the name of a business")
        case .silent:
            String(localized: "\(record.silentItems.map(\.name).joinedByAnd) stopped arriving", comment: "%@ is one or more items, such as “Sleep and Steps”")
        case .nothing, .stuck: String(localized: "Nothing has arrived yet")
        case .sent: String(localized: "Your data was sent")
        case .ended: String(localized: "This has ended", comment: "Sharing data with a business")
        }
    }

    private var detail: String? {
        switch status {
        case .arriving: record.lastSent.map { String(localized: "Last sent \($0.ago)", comment: "%@ is a time such as “4 min. ago” or “just now”") }
        case .sending, .waiting: String(localized: "Keep \(AppName.current) open.", comment: "%@ is the name of this app")
        case .overLimit: MemberPlan.uncovered(record.business, limit: model.sharingPolicy.maximumTypes ?? 0)
        case .serverDown: String(localized: "Nothing is lost. It goes when their server is back.", comment: "It: the health data")
        case .silent, .nothing: String(localized: "Health access is probably off.", comment: "Health is Apple’s app")
        case .unapproved: String(localized: "Nothing is sent until they approve you.", comment: "They: a business")
        case .stuck: String(localized: "Check your internet and Health access.", comment: "Health is Apple’s app")
        case .pausedByBusiness, .ended: String(localized: "Nothing more is sent.")
        case .paused, .sent: nil
        }
    }
}

// MARK: - Messages

struct MessageRow: View {
    let message: MemberInbox.Message
    let isNew: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if isNew { Text("\(Image(systemName: "circle.fill")) New", comment: "%@ is a dot; marks a message that was not read").foregroundStyle(.tint).fontWeight(.semibold) }
                Text(message.sentAt.shown(.relative(presentation: .named))).foregroundStyle(.secondary)
            }
            .font(.footnote)
            .imageScale(.small)
            // Verbatim: the business's own words, never read as formatting.
            Text(verbatim: message.text)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - A request for more data

struct RequestLabel: View {
    let request: MemberInbox.Request

    var body: some View {
        HStack(spacing: 12) {
            TypeIcon(symbol: "plus.circle.fill", color: .accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.title(request)).font(.headline)
                Text("You decide.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.request")
    }

    static func title(_ request: MemberInbox.Request) -> String {
        // Small letters only in English: German, for one, never writes a noun so.
        let isEnglish = AppLanguage.code == "en"
        let name = request.items.first.map { isEnglish ? $0.name.lowercased() : $0.name } ?? ""
        return request.items.count == 1
            ? String(localized: "Share your \(name) too?", comment: "%@ is an item of health data, such as “sleep”")
            : String(localized: "Share more?", comment: "A business asks for more health data")
    }
}

struct RequestView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let record: MemberRecord
    let request: MemberInbox.Request
    @State private var declined: Set<String> = []
    @State private var isBusy = false
    @State private var problem: String?

    private var selection: [String] { request.items.map(\.key).filter { !declined.contains($0) } }

    var body: some View {
        List {
            MemberHeader(invitation: record.invitation, title: RequestLabel.title(request))
            if let note = request.note, !note.isEmpty { Section { Text(verbatim: "“\(note)”") } }
            Section("What they would get") {
                MemberItems(items: request.items) { item in
                    if request.items.count == 1 {
                        MemberItemRow(item: item, detail: item.detail)
                    } else {
                        Toggle(isOn: Binding(
                            get: { !declined.contains(item.key) },
                            set: { on in if on { declined.remove(item.key) } else { declined.insert(item.key) } }
                        )) { MemberItemRow(item: item, detail: item.detail) }
                    }
                }
            }
            Section { LabeledContent(String(localized: "Goes to", comment: "Followed by the server that receives the data"), value: record.server) }
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .navigationBarTitleDisplayMode(.inline)
        .disabled(isBusy)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 4) {
                if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
                Button { answer(selection) } label: {
                    ZStack {
                        Text("Share", comment: "Button: shares the health data that was asked for").opacity(isBusy ? 0 : 1)
                        if isBusy { ProgressView() }
                    }
                    .frame(maxWidth: .infinity)
                }
                .filledButtonStyle()
                .controlSize(.large)
                .disabled(selection.isEmpty)
                .accessibilityIdentifier("request.accept")
                Button("No, Thanks") { answer([]) }.frame(minHeight: 44).accessibilityIdentifier("request.decline")
            }
            .disabled(isBusy)
            .linkBar()
        }
    }

    private func answer(_ selection: [String]) {
        isBusy = true
        Task {
            let isDone = await model.answer(request, selection: selection, for: record)
            isBusy = false
            if isDone { dismiss() } else { problem = model.memberships.problem }
        }
    }
}

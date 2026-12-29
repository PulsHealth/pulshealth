import SwiftUI
import PulsHealthSync

/// What the person shares with one business: when each item was last sent, and
/// pausing or leaving.
struct MemberConnectionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    var title = String(localized: "What you share", comment: "Title of the page about one connection")
    /// In place of the name and the status, for a page that is not led to.
    var top: AnyView?
    @State private var asksHowToResume = false
    @State private var asksToLeave = false
    @State private var isBusy = false
    /// Items being switched on: on once PulsHealth agrees.
    @State private var turningOn: Set<String> = []

    private var memberships: MembershipModel { model.memberships }
    private var policy: SyncAccessPolicy { model.sharingPolicy }

    var body: some View {
        if let record = memberships.connections.first(where: { $0.id == id }) {
            page(record)
        } else {
            ContentUnavailableView("You left", systemImage: "person.2.slash", description: Text("Nothing more is sent."))
        }
    }

    private func page(_ record: MemberRecord) -> some View {
        List {
            if let top {
                top
            } else {
                header(record)
                attention(record)
            }
            items(record)
            Section {
                if MemberPlan.showsDestination { LabeledContent(String(localized: "Goes to", comment: "Followed by the server that receives the data"), value: record.server) }
                LabeledContent(String(localized: "Known to them as", comment: "Followed by the name or code a business knows the person by"), value: record.knownAs)
                if let email = record.email, email != record.knownAs { LabeledContent("Email", value: email) }
                if let end = record.connection.endsAt { LabeledContent(String(localized: "Ends", comment: "Followed by the date the sharing ends"), value: end.longDay) }
                if !record.isOver, !record.invitation.isOnce, record.connection.reminders != .off {
                    Toggle("Remind me if it stops", isOn: Binding(
                        get: { !model.reminders.muted.contains(id) }, set: { model.reminders.setMuted(!$0, id) }))
                }
                NavigationLink("Privacy details") {
                    LinkPrivacyDetails(
                        notes: MemberReview(record.invitation).privacyNotes + MemberPlan.privacyNotes(record.business),
                        notice: record.invitation.business.noticeLink)
                }
            }
            actions(record)
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .navigationTitle(title)
        .keepsLargeTitle()
        .navigationBarTitleDisplayMode(top == nil ? .inline : .large)
        .refreshable { memberships.sync(id) }
    }

    private func header(_ record: MemberRecord) -> some View {
        Section {
            HStack(spacing: 12) {
                MemberLogo(business: record.invitation.business)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: record.business).font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
                    HStack(spacing: 6) {
                        if isSendingFirstCopy(record) { ProgressView().controlSize(.mini) }
                        Text(summary(record)).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 20, leading: 4, bottom: 4, trailing: 4))
        }
    }

    private func isSendingFirstCopy(_ record: MemberRecord) -> Bool {
        record.status(isSyncing: memberships.syncing.contains(id), policy: policy) == .syncing
    }

    private func summary(_ record: MemberRecord) -> String {
        if isSendingFirstCopy(record) { return String(localized: "Sending. Keep \(AppName.current) open.", comment: "%@ is the name of this app") }
        if !record.isOver, record.isPausedByBusiness { return String(localized: "Paused by \(record.business)", comment: "%@ is the name of a business") }
        if !record.isPausedByPerson, record.isWaiting { return String(localized: "Waiting for \(record.business) to approve you", comment: "%@ is the name of a business") }
        let status = record.status(isSyncing: false, policy: policy).label
        return record.lastSent.map {
            String(localized: "\(status), last sent \($0.ago)", comment: "The status, such as “Active”, and a time such as “4 min. ago” or “just now”")
        } ?? String(localized: "\(status), nothing sent yet", comment: "%@ is the status, such as “Active”")
    }

    @ViewBuilder private func attention(_ record: MemberRecord) -> some View {
        if record.isOver || record.isPausedByPerson || record.isPausedByBusiness || record.isWaiting {
        } else if record.isOverPlan(policy) {
            Section {
                MemberPlanLink(limit: .types)
            } footer: {
                Text(MemberPlan.uncovered(record.business, limit: policy.maximumTypes ?? 0))
            }
        } else if record.serverError != nil {
            Section {
                Label(String(localized: "\(record.business)’s server isn’t taking data right now. Nothing is lost: \(AppName.current) keeps trying.", comment: "The name of a business, then the name of this app"), systemImage: "exclamationmark.triangle")
                    .font(.subheadline)
            }
        } else if !record.silent.isEmpty {
            Section {
                NavigationLink {
                    MemberAccessGuide(id: id)
                } label: {
                    Label("Check Health access", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
        }
    }

    private func items(_ record: MemberRecord) -> some View {
        Section("What they get") {
            MemberItems(items: record.invitation.collection.items.filter { record.connection.agreed.contains($0.key) }) { item in
                // Until anything was sent, the header says so for all of them.
                let detail = record.sent[item.key].map { String(localized: "Last sent \($0.ago)", comment: "%@ is a time such as “4 min. ago” or “just now”") }
                    ?? (record.lastSent == nil ? item.detail : String(localized: "Nothing sent yet"))
                if let isOn = record.isOn(item) {
                    Toggle(isOn: Binding(
                        get: { isOn || turningOn.contains(item.key) }, set: { on in set(item, on: on) }
                    )) { MemberItemRow(item: item, detail: isOn ? detail : String(localized: "Off", comment: "The person does not share this item")) }
                } else {
                    MemberItemRow(item: item, detail: detail)
                }
            }
        }
    }

    // MARK: - Pausing and leaving

    private func actions(_ record: MemberRecord) -> some View {
        Section {
            if record.isOver {
                Button("Remove from This List", role: .destructive) {
                    dismiss()
                    memberships.remove(id)
                }
            } else {
                if record.isPausedByPerson {
                    // Says so right here: the header may have scrolled away.
                    // Not a `LabeledContent`: that reads as one button, "Paused, Resume".
                    HStack {
                        Text("Paused", comment: "Status of a connection")
                        Spacer()
                        Button(String(localized: "Resume", comment: "Button: goes on sending after a pause")) { asksHowToResume = true }
                            .buttonStyle(.borderless)
                            .confirmationDialog(
                                "Send what was recorded while paused?", isPresented: $asksHowToResume, titleVisibility: .visible
                            ) {
                                Button("Send It Too") { resume(skipping: false) }
                                Button("Leave It Out") { resume(skipping: true) }
                            }
                    }
                } else if !record.isPausedByBusiness {
                    Button(String(localized: "Pause", comment: "Button: stops sending for now")) { perform { await memberships.pause(id) } }
                }
                Button(String(localized: "Leave", comment: "Button: stops sharing with a business for good"), role: .destructive) { asksToLeave = true }
                    .confirmationDialog(
                        "Leave \(record.business)?", isPresented: $asksToLeave, titleVisibility: .visible
                    ) {
                        Button(String(localized: "Leave", comment: "Button: stops sharing with a business for good"), role: .destructive) {
                            dismiss()
                            Task { await memberships.leave(id) }
                        }
                    } message: {
                        Text("Nothing more is sent. Ask \(record.business) to delete what it already has.", comment: "%@ is the name of a business")
                    }
            }
        } footer: {
            if let problem = memberships.problem { Text(problem).foregroundStyle(.red) }
        }
        .disabled(isBusy)
    }

    private func set(_ item: MemberInvitation.Item, on: Bool) {
        if on { turningOn.insert(item.key) }
        Task {
            await memberships.set(item, on: on, in: id)
            turningOn.remove(item.key)
        }
    }

    private func resume(skipping: Bool) { perform { await memberships.resume(id, skipping: skipping) } }

    private func perform(_ action: @escaping @MainActor () async -> Void) {
        isBusy = true
        Task {
            await action()
            isBusy = false
        }
    }
}

/// How to turn Health access back on. iOS does not say that it is off: all the
/// app can see is that an item which had readings now has none.
struct MemberAccessGuide: View {
    @Environment(AppModel.self) private var model
    let id: UUID

    private var record: MemberRecord? { model.memberships.connections.first { $0.id == id } }

    var body: some View {
        List {
            if let record, !record.itemsToCheck.isEmpty {
                let names = record.itemsToCheck.map(\.name).joinedByAnd
                Section {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(record.silent.isEmpty ? "Nothing has arrived yet" : "\(names) stopped arriving", comment: "%@ is one or more items, such as “Sleep and Steps”").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                        Text("Health access is probably off. Apple doesn’t let apps check.").foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 20, leading: 4, bottom: 4, trailing: 4))
                }
                Section("Turn it back on") {
                    step(1, String(localized: "Open the Settings app", comment: "A step; the iPhone’s Settings app"))
                    step(2, String(localized: "Tap Privacy & Security, then Health", comment: "A step; use the names in the iPhone’s Settings app"))
                    step(3, String(localized: "Tap \(AppName.current)", comment: "A step; %@ is the name of this app"))
                    step(4, String(localized: "Turn on \(names)", comment: "A step; %@ is one or more items, such as “Sleep and Steps”"))
                }
            } else {
                RequestOutcomeHeader(symbol: "checkmark.circle.fill", color: .green, title: String(localized: "It’s arriving", comment: "The data that had stopped"))
            }
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .navigationTitle("Health access")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if record?.itemsToCheck.isEmpty == false {
                LinkContinueBar(
                    problem: nil, agreement: nil, isBusy: model.memberships.syncing.contains(id), canContinue: true,
                    identifier: "healthAccess", title: String(localized: "Check now", comment: "Button")
                ) { model.memberships.sync(id) }
            }
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "\(number).circle.fill").foregroundStyle(.tint)
        }
    }
}

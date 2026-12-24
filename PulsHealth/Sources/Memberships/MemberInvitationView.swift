import SwiftUI
import PulsHealthSync
import UIKit

/// An invitation from a business, a study or a team: what they get, who they
/// know the person as, and Continue. A study's own consent form comes in
/// between. The facts and the wording are `MemberReview`'s; what the last
/// Continue does is `MembershipModel.join`.
struct MemberInvitationView: View {
    private enum Step: Hashable { case consent, share, identity, privacy, reminders }

    @Environment(AppModel.self) private var model
    /// What the sheet was opened with.
    let opened: MembershipModel.Offer
    /// What it keeps showing while it closes.
    @State private var latest: MembershipModel.Offer?
    @State private var path: [Step] = []
    @State private var knownAs = ""
    @State private var email = ""
    @State private var joiningAs = ""
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    private enum Field { case knownAs, email }
    @FocusState private var field: Field?

    private var memberships: MembershipModel { model.memberships }
    private var offer: MembershipModel.Offer { memberships.offer ?? latest ?? opened }
    /// `join` asks for the current one again before it does anything.
    private var policy: SyncAccessPolicy { model.sharingPolicy }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                switch offer.state {
                case .loading: ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                case .failed(let reason): failure(reason)
                case .open(let review): invitation(review)
                }
            }
            .navigationTitle("Invitation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not Now") { memberships.close() }.disabled(memberships.isJoining)
                }
            }
            .navigationDestination(for: Step.self) { step in
                if case .open(let review) = offer.state {
                    switch step {
                    case .consent: consentForm(review)
                    case .share: share(review)
                    case .identity: identity(review)
                    case .reminders: reminders(review)
                    case .privacy:
                        LinkPrivacyDetails(
                            notes: review.privacyNotes + MemberPlan.privacyNotes(review.business), notice: review.invitation.business.noticeLink)
                    }
                }
            }
        }
        .interactiveDismissDisabled(memberships.isJoining)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { Task { await model.reminders.refreshStatus() } }
        }
        .onChange(of: memberships.offer, initial: true) { _, offer in
            guard let offer else { return }
            latest = offer
            // It is being read again, so what was agreed to may have changed.
            if offer.state == .loading { path = [] }
        }
    }

    private func failure(_ reason: String) -> some View {
        ContentUnavailableView {
            Label("Can’t open this invitation", systemImage: "envelope.badge.shield.half.filled")
        } description: {
            Text(reason)
        } actions: {
            Button("Try Again") { Task { await memberships.read() } }.buttonStyle(.bordered)
        }
    }

    // MARK: - What they get

    private func invitation(_ review: MemberReview) -> some View {
        let hasForm = review.invitation.consentText != nil
        return List {
            Group {
                MemberHeader(invitation: review.invitation, title: review.invitation.collection.title)
                items(review)
                howItWorks(review)
            }
            .disabled(memberships.isJoining)
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .scrollIndicatorsFlash(onAppear: true)
        .safeAreaInset(edge: .bottom) {
            if hasForm {
                LinkContinueBar(
                    problem: memberships.joiningProblem, agreement: nil, isBusy: false,
                    canContinue: review.canContinue(policy), identifier: "invitation", title: "Read the consent form"
                ) { path.append(.consent) }
            } else {
                continueBar(review)
            }
        }
    }

    /// After a consent form: agreeing to take part and agreeing to share health
    /// data are two answers. The page before the form said what each item is.
    private func share(_ review: MemberReview) -> some View {
        let items = review.invitation.collection.items.filter { review.selection.contains($0.key) }
        return List {
            Group {
                MemberHeader(invitation: review.invitation, title: "Share your data with \(review.business)?")
                Section("What they get") {
                    MemberItems(items: items) { MemberItemRow(item: $0) }
                }
            }
            .disabled(memberships.isJoining)
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) { continueBar(review) }
    }

    private func items(_ review: MemberReview) -> some View {
        Section("What they get") {
            MemberItems(items: review.invitation.collection.items) { item in
                let detail = item.isAvailable ? item.detail : "Not available on this iPhone"
                if let isOn = review.isOn(item) {
                    Toggle(isOn: Binding(
                        get: { isOn }, set: { on in memberships.edit { $0.set(item, on: on) } }
                    )) { MemberItemRow(item: item, detail: detail) }
                } else {
                    MemberItemRow(item: item, detail: detail)
                }
            }
        }
    }

    private func howItWorks(_ review: MemberReview) -> some View {
        Section {
            if review.invitation.isOnce { LabeledContent("How often", value: "Once, nothing after that") }
            if MemberPlan.showsDestination { LabeledContent("Goes to", value: review.invitation.collection.server) }
            // What joining confirms, so it stays on the page itself.
            LabeledContent("Age", value: "18 or older")
            LabeledContent("Starts from", value: review.start(policy).map(\.longDay) ?? "Your first reading")
            if !review.invitation.isOnce {
                LabeledContent("Ends", value: review.invitation.collection.endsAt.map(\.longDay) ?? "When you leave")
            }
            if !review.invitation.covered, review.typesOverLimit(policy) > 0 {
                MemberPlanLink(limit: .types)
            } else if !review.invitation.covered, let plan = MemberPlan.ownPlan, let days = policy.historyDays, review.isShortened(policy) {
                LabeledContent("Your plan", value: "\(plan), last \(days) days")
                MemberPlanLink(limit: .history)
            }
            if !review.invitation.isOnce, let days = review.invitation.collection.reminders.afterDays {
                LabeledContent("Reminder", value: "After \(days) \(days == 1 ? "day" : "days") without data")
            }
            // The study's own words: nobody at PulsHealth looks the number up.
            if let approval = review.invitation.collection.ethicsRef { LabeledContent("Ethics approval", value: approval) }
            if let code = review.invitation.code { LabeledContent("Known to them as", value: code) }
        } header: {
            Text("How it works")
        } footer: {
            let excess = review.typesOverLimit(policy)
            if excess > 0, let limit = policy.maximumTypes {
                Text(MemberPlan.tooMany(limit: limit, excess: excess))
            }
        }
    }

    private func continueBar(_ review: MemberReview) -> some View {
        LinkContinueBar(
            problem: memberships.joiningProblem, agreement: review.agreement, isBusy: memberships.isJoining,
            canContinue: review.canContinue(policy), identifier: "invitation", showDetails: { path.append(.privacy) }
        ) {
            if let code = review.invitation.code, review.invitation.asksForCode {
                proceed(review, as: code)
            } else {
                path.append(.identity)
            }
        }
    }

    // MARK: - A study's consent form

    private func consentForm(_ review: MemberReview) -> some View {
        let text = review.invitation.consentText ?? ""
        return ScrollView {
            Text(review.invitation.consentLines.reduce(into: AttributedString()) { form, line in
                var piece = AttributedString(line.text + "\n")
                if line.isHeading { piece.font = .headline }
                form += piece
            })
                .textSelection(.enabled)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(20)
        }
        .scrollIndicatorsFlash(onAppear: true)
        .navigationTitle("Consent form")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: text, subject: Text("Consent form, \(review.business)")).labelStyle(.iconOnly)
                    .accessibilityLabel("Save a copy")
            }
        }
        .safeAreaInset(edge: .bottom) {
            LinkContinueBar(
                problem: nil, agreement: nil, isBusy: false, canContinue: true, identifier: "invitation.consent",
                title: "I agree to take part"
            ) { path.append(.share) }
        }
    }

    // MARK: - Who is joining

    private var typedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Catches a slip, no more: only the business can tell whose it is.
    static func isEmail(_ text: String) -> Bool {
        text.count <= 254 && text.wholeMatch(of: /[^\s@]+@[^\s@.]+(\.[^\s@.]+)+/) != nil
    }

    private func identity(_ review: MemberReview) -> some View {
        let asksForCode = review.invitation.asksForCode
        let asksForEmail = review.invitation.asksForEmail, asksForName = review.invitation.asksForName
        let typed = !asksForName && !asksForCode ? typedEmail : knownAs.trimmingCharacters(in: .whitespacesAndNewlines)
        return List {
            Section {
                VStack(spacing: 14) {
                    MemberLogo(business: review.invitation.business, side: 56)
                    Text(asksForCode ? "Enter your code" : "Tell \(review.business) who you are")
                        .font(.title2.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text(asksForCode ? "\(review.business) gave it to you." : "They see this next to your data. You don’t need an account.")
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            }
            Section {
                if asksForCode || asksForName {
                    TextField(
                        asksForCode ? "Your code" : review.invitation.asksName == true || asksForEmail ? "Name" : "Name or email",
                        text: $knownAs)
                        .textContentType(asksForCode ? nil : .name)
                        .textInputAutocapitalization(asksForCode ? .characters : .words)
                        .autocorrectionDisabled()
                        .focused($field, equals: .knownAs)
                        .submitLabel(asksForEmail ? .next : .done)
                        .onSubmit { if asksForEmail { field = .email } }
                        .disabled(memberships.isJoining)
                        .accessibilityIdentifier("invitation.knownAs")
                }
                if asksForEmail {
                    TextField("Email", text: $email)
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($field, equals: .email)
                        .submitLabel(.done)
                        .disabled(memberships.isJoining)
                        .accessibilityIdentifier("invitation.email")
                }
            }
        }
        .contentMargins(.top, 0, for: .scrollContent)
        .listSectionSpacing(.compact) // Both fields fit above the keyboard.
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(memberships.isJoining)
        .onAppear { field = asksForCode || asksForName ? .knownAs : .email }
        .safeAreaInset(edge: .bottom) {
            LinkContinueBar(
                problem: memberships.joiningProblem, agreement: nil, isBusy: memberships.isJoining,
                canContinue: !typed.isEmpty && (!asksForEmail || Self.isEmail(typedEmail)), identifier: "invitation.identity"
            ) { proceed(review, as: String(typed.prefix(asksForName || asksForCode ? 120 : 254))) }
        }
    }

    // MARK: - Reminders

    /// The last step, for an iPhone that would not show this business's
    /// reminders. Either answer joins.
    private func proceed(_ review: MemberReview, as name: String) {
        guard model.shouldAskAboutNotifications(for: review.invitation) else {
            return join(as: name)
        }
        field = nil
        joiningAs = name
        path.append(.reminders)
    }

    private func reminders(_ review: MemberReview) -> some View {
        let isDenied = model.reminders.status == .denied
        let question = MemberPlan.notificationQuestion(review.business)
        return ReminderQuestion(
            title: question.title, detail: question.detail,
            accept: isDenied ? "Open iPhone Settings" : question.accept, decline: isDenied ? "Continue" : "Not Now",
            problem: memberships.joiningProblem, isBusy: memberships.isJoining
        ) { accepted in
            if accepted, isDenied {
                openURL(URL(string: UIApplication.openNotificationSettingsURLString)!)
            } else {
                Task {
                    if accepted { await model.reminders.allowAlerts() }
                    join(as: joiningAs)
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(memberships.isJoining)
    }

    private func join(as knownAs: String) {
        field = nil
        Task { await model.joinBusiness(as: knownAs, email: typedEmail) }
    }
}

// MARK: - Parts the invitation and the connection's page share

/// Who asks, and that PulsHealth checked them.
struct MemberHeader: View {
    let invitation: MemberInvitation
    let title: String

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    MemberLogo(business: invitation.business)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: invitation.business.name).font(.headline)
                        if invitation.business.verified {
                            // Not a Label: a list spaces its icon like a row's.
                            Text("\(Image(systemName: "checkmark.seal.fill")) \(invitation.collection.ethicsRef == nil ? "Verified business" : "Verified")")
                                .accessibilityLabel(invitation.collection.ethicsRef == nil ? "Verified business" : "Verified")
                                .font(.footnote)
                                .foregroundStyle(.tint)
                        }
                    }
                }
                Text(verbatim: title)
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
            }
            .fixedSize(horizontal: false, vertical: true)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 20, leading: 4, bottom: 4, trailing: 4))
        }
    }
}

/// The business's logo, or its first letter until there is one.
struct MemberLogo: View {
    let business: MemberInvitation.Business
    var side: CGFloat = 52

    var body: some View {
        AsyncImage(url: business.logo) { image in
            image.resizable().scaledToFit()
        } placeholder: {
            ZStack {
                Color.accentColor
                Text(business.name.prefix(1).uppercased())
                    .font(.system(size: side * 0.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side * 0.28, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// A row for each item, or, when there are many, a row for each category that
/// opens to its items.
struct MemberItems<Row: View>: View {
    /// More than this is a list nobody reads.
    static var longest: Int { 12 }

    let items: [MemberInvitation.Item]
    @ViewBuilder let row: (MemberInvitation.Item) -> Row

    private var groups: [(group: HealthTypeDescriptor.Group, items: [MemberInvitation.Item])] {
        let byGroup = Dictionary(grouping: items) { HealthTypeCatalog.descriptor(for: $0.type)?.group ?? .other }
        return HealthTypeDescriptor.Group.inOrder.compactMap { group in byGroup[group].map { (group, $0) } }
    }

    var body: some View {
        if items.count <= Self.longest {
            ForEach(items) { row($0) }
        } else {
            ForEach(groups, id: \.group) { group, items in
                if items.count == 1 {
                    row(items[0])
                } else {
                    DisclosureGroup {
                        ForEach(items) { row($0) }
                    } label: {
                        // A route is its own kind of data; an average and a maximum are not.
                        let types = Set(items.map { $0.isRoutes ? $0.key : $0.type }).count
                        LinkDataRow(icon: TypeIcon(group), name: group.rawValue, detail: "\(types) \(types == 1 ? "type" : "types")")
                            .accessibilityElement(children: .combine)
                    }
                    .accessibilityIdentifier("items.\(group.key)")
                }
            }
        }
    }
}

/// One item of an invitation, and how much of it or when it was last sent.
struct MemberItemRow: View {
    let item: MemberInvitation.Item
    var detail: String? = nil

    var body: some View {
        LinkDataRow(icon: icon, name: item.name, detail: detail).accessibilityElement(children: .combine)
    }

    private var icon: TypeIcon {
        if item.isRoutes { return TypeIcon(symbol: "map", color: HealthTypeDescriptor.Group.workouts.color) }
        return HealthTypeCatalog.descriptor(for: item.type).map { TypeIcon($0) }
            ?? TypeIcon(symbol: "heart", color: .secondary)
    }
}

extension MemberInvitation.Business {
    var noticeLink: (title: String, address: URL)? { privacyNotice.map { ("\(name)’s privacy notice", $0) } }
}

extension Date {
    var longDay: String { formatted(.dateTime.day().month(.wide).year()) }
}

/// Shows the invitation over whatever is on screen, attached in the same two
/// places as `setupLinkReview` for the same reason.
private struct MemberInvitationModifier: ViewModifier {
    @Environment(AppModel.self) private var model
    let canPresent: Bool

    func body(content: Content) -> some View {
        content.sheet(item: Binding(
            get: { canPresent ? model.memberships.offer : nil },
            set: { if $0 == nil { model.memberships.close() } }
        )) { offer in
            MemberInvitationView(opened: offer).environment(model)
                .onAppear { model.memberships.isInvitationOnScreen = true }
                .onDisappear { model.memberships.isInvitationOnScreen = false }
        }
    }
}

extension View {
    func memberInvitation(canPresent: Bool) -> some View {
        modifier(MemberInvitationModifier(canPresent: canPresent))
    }
}

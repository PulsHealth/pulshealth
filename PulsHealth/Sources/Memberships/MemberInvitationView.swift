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
                    canContinue: review.canContinue(policy), identifier: "invitation", title: String(localized: "Read the consent form", comment: "Button")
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
                MemberHeader(invitation: review.invitation, title: String(localized: "Share your data with \(review.business)?", comment: "%@ is the name of a business"))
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
                let detail = item.isAvailable ? item.detail : String(localized: "Not available on this iPhone")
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
            if review.invitation.isOnce { LabeledContent("How often", value: String(localized: "Once, nothing after that", comment: "How often data is sent")) }
            if MemberPlan.showsDestination { LabeledContent(String(localized: "Goes to", comment: "Followed by the server that receives the data"), value: review.invitation.collection.server) }
            // What joining confirms, so it stays on the page itself.
            LabeledContent(String(localized: "Age", comment: "How old someone has to be"), value: String(localized: "18 or older", comment: "Age"))
            LabeledContent(
                String(localized: "Starts from", comment: "Followed by the date of the oldest data that is sent"),
                value: review.start(policy).map(\.longDay) ?? String(localized: "Your first reading", comment: "After “Starts from”: everything there is"))
            if !review.invitation.isOnce {
                LabeledContent(
                    String(localized: "Ends", comment: "Followed by the date the sharing ends"),
                    value: review.invitation.collection.endsAt.map(\.longDay) ?? String(localized: "When you leave", comment: "After “Ends”"))
            }
            // Never who pays, or that anyone does. Without a business's plan the
            // person's own limits count, and they have to know those.
            if review.typesOverLimit(policy) > 0 {
                MemberPlanLink(limit: .types)
            } else if let plan = MemberPlan.ownPlan, let days = policy.historyDays, review.isShortened(policy) {
                LabeledContent("Your plan", value: String(localized: "\(plan), last \(days) days", comment: "The name of a plan, and how far back it sends data"))
                MemberPlanLink(limit: .history)
            }
            if !review.invitation.isOnce, let days = review.invitation.collection.reminders.afterDays {
                LabeledContent(
                    String(localized: "Reminder", comment: "Followed by when it comes"),
                    value: String(localized: "After \(days) days without data", comment: "When a reminder comes"))
            }
            // The study's own words: nobody at PulsHealth looks the number up.
            if let approval = review.invitation.collection.ethicsRef { LabeledContent(String(localized: "Ethics approval", comment: "Followed by the number of a study’s approval"), value: approval) }
            if let code = review.invitation.code { LabeledContent(String(localized: "Known to them as", comment: "Followed by the name or code a business knows the person by"), value: code) }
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
                ShareLink(item: text, subject: Text("Consent form, \(review.business)", comment: "Subject of an email; %@ is the name of a study")).labelStyle(.iconOnly)
                    .accessibilityLabel("Save a copy")
            }
        }
        .safeAreaInset(edge: .bottom) {
            LinkContinueBar(
                problem: nil, agreement: nil, isBusy: false, canContinue: true, identifier: "invitation.consent",
                title: String(localized: "I agree to take part", comment: "Button")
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
                    Text(asksForCode ? "Enter your code" : "Tell \(review.business) who you are", comment: "%@ is the name of a business")
                        .font(.title2.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text(asksForCode ? "\(review.business) gave it to you." : "They see this next to your data. You don’t need an account.", comment: "%@ is the name of a business")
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
            accept: isDenied ? String(localized: "Open iPhone Settings", comment: "Button") : question.accept,
            decline: isDenied ? String(localized: "Continue", comment: "Button") : String(localized: "Not Now", comment: "Button"),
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
                            (invitation.collection.ethicsRef == nil
                                ? Text("\(Image(systemName: "checkmark.seal.fill")) Verified business", comment: "%@ is a check mark")
                                : Text("\(Image(systemName: "checkmark.seal.fill")) Verified", comment: "%@ is a check mark; a business or study that PulsHealth checked"))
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

/// The items of an invitation, as short as `TypeRows` makes them.
struct MemberItems<Row: View>: View {
    let items: [MemberInvitation.Item]
    @ViewBuilder let row: (MemberInvitation.Item) -> Row

    var body: some View {
        // A choice among many is not hidden in a category. Routes have their
        // place below Workouts.
        let choices = items.filter { $0.optional && !$0.isRoutes }
        let staysInSight = choices.count <= 3 && items.count > TypeRows<MemberInvitation.Item, Row>.longest
        if staysInSight { ForEach(choices) { row($0) } }
        TypeRows(items: staysInSight ? items.filter { !$0.optional || $0.isRoutes } : items, type: \.type, row: row)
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
    var noticeLink: (title: String, address: URL)? { privacyNotice.map { (String(localized: "\(name)’s privacy notice", comment: "A link; %@ is the name of a business"), $0) } }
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

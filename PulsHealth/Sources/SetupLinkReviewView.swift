import SwiftUI
import PulsHealthSync

/// The one screen between a setup link and a running sync: who asks, for what,
/// and from when. The facts and the wording are
/// `SetupLinkReview`'s; what Continue does is `AppModel.acceptSetup`.
///
/// Every type can be switched off, because the link's author chose the list
/// and the person whose data it is did not. Cancel turns the server down. It is
/// not a way around a permission request, and the screen says nothing about
/// iOS's own sheet: that one follows Continue, and has its own answers.
struct SetupLinkReviewView: View {
    @Environment(AppModel.self) private var model
    /// What the sheet was opened with; what it keeps showing while it closes.
    let opened: SetupLinkReview
    @State private var showsPrivacyDetails = false

    private var review: SetupLinkReview { model.setupReview ?? opened }
    /// `acceptSetup` asks for the current one again before it does anything.
    private var policy: SyncAccessPolicy { model.setupPolicy(for: review.payload) }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    LinkHeader(server: review.serverLabel, title: review.title)
                    LinkMessage(message: review.payload.message)
                    LinkNotices(notices: review.notices)
                    planSection
                    LinkDataSection(review: review, edit: model.editSetup)
                    detailsSection
                }
                .disabled(model.isAcceptingSetup)
            }
            .contentMargins(.top, 0, for: .scrollContent)
            // The bar can end exactly where a row does, hiding that there is more.
            .scrollIndicatorsFlash(onAppear: true)
            .navigationTitle("Request")
            .navigationBarTitleDisplayMode(.inline)
            .linkPrivacyDetails(isPresented: $showsPrivacyDetails, notes: review.privacyNotes)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { model.dismissSetup() }
                        .disabled(model.isAcceptingSetup)
                }
            }
            .safeAreaInset(edge: .bottom) {
                LinkContinueBar(
                    problem: model.setupProblem, agreement: SetupLinkReview.agreement, isBusy: model.isAcceptingSetup,
                    canContinue: review.canContinue(policy), identifier: "setupLink",
                    showDetails: { showsPrivacyDetails = true }
                ) { Task { await model.acceptSetup() } }
            }
        }
        .interactiveDismissDisabled(model.isAcceptingSetup)
        // Pro was bought from here, or was only now confirmed.
        .onChange(of: policy) { _, policy in model.editSetup { $0.fit(to: policy) } }
    }

    /// Five are switched on already, so this is only how to get the rest.
    @ViewBuilder private var planSection: some View {
        if let notice = review.planNotice {
            Section {
                NavigationLink { ProView(context: .syncTypes) } label: {
                    LabeledContent(notice) { Text("See Pro").foregroundStyle(.tint) }
                }
                .accessibilityIdentifier("setupLink.plan")
            }
        }
    }

    // MARK: - From when, and what the plan allows

    private var detailsSection: some View {
        Section {
            LabeledContent("Starts from") {
                Text(startDate, format: .dateTime.day().month(.wide).year())
            }
            if review.typesOverLimit(policy) > 0, review.planNotice == nil {
                NavigationLink("See PulsHealth Pro") { ProView(context: .syncTypes) }
            }
        } footer: {
            if let notice = review.limitNotice(policy) { Text(notice) }
        }
    }

    /// The sync never goes further back than the plan allows, whatever the
    /// configuration says, so neither does the date shown here.
    private var startDate: Date { max(review.startDate, policy.earliestDate() ?? review.startDate) }
}

/// Shows the review over whatever is on screen. Attached twice, like the
/// pairing-link prompt and for the same reason: a sheet cannot come up from
/// underneath the first-run cover. `canPresent` keeps it to one of them.
private struct SetupLinkReviewModifier: ViewModifier {
    @Environment(AppModel.self) private var model
    let canPresent: Bool
    @Binding var isShown: Bool

    func body(content: Content) -> some View {
        content.sheet(item: Binding(
            get: { canPresent ? model.setupReview : nil },
            // Swiping the sheet away is Cancel.
            set: { if $0 == nil { model.dismissSetup() } }
        ), onDismiss: { isShown = false }) { review in
            SetupLinkReviewView(opened: review).environment(model)
                .onAppear { isShown = true }
        }
    }
}

extension View {
    /// `isShown` stays true until the sheet has finished closing.
    func setupLinkReview(canPresent: Bool, isShown: Binding<Bool> = .constant(false)) -> some View {
        modifier(SetupLinkReviewModifier(canPresent: canPresent, isShown: isShown))
    }
}

import SwiftUI
import PulsHealthSync

/// The one screen between a setup link and a running sync: who asks, for what,
/// and what continuing would replace. The facts and the wording are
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
    private var policy: SyncAccessPolicy { model.subscriptions.hasPro ? .unrestricted : .free }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    LinkHeader(server: review.serverLabel, title: SetupLinkReview.title)
                    LinkNotices(notices: review.notices)
                    LinkDataSection(review: review, edit: model.editSetup)
                    detailsSection
                    LinkPrivacyRow(identifier: "setupLink.privacy", isPresented: $showsPrivacyDetails)
                }
                .disabled(model.isAcceptingSetup)
            }
            .contentMargins(.top, 0, for: .scrollContent)
            // The bar can end exactly where a row does, hiding that there is more.
            .scrollIndicatorsFlash(onAppear: true)
            .navigationTitle("Setup link")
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
                    canContinue: review.canContinue(policy), identifier: "setupLink"
                ) { Task { await model.acceptSetup() } }
            }
        }
        .interactiveDismissDisabled(model.isAcceptingSetup)
    }

    // MARK: - From when, and what the plan allows

    private var detailsSection: some View {
        Section {
            LabeledContent("Starts from") {
                Text(startDate, format: .dateTime.day().month(.wide).year())
            }
            if let limit = policy.maximumTypes {
                LabeledContent("Your plan") {
                    Text("Free, \(review.selection.typeIdentifiers.count) of \(limit) types")
                }
                if review.typesOverLimit(policy) > 0 {
                    NavigationLink("See PulsHealth Pro") {
                        ProView(context: .syncTypes(review.selection.typeIdentifiers.count))
                    }
                }
            }
        } footer: {
            let excess = review.typesOverLimit(policy)
            if excess > 0, let limit = policy.maximumTypes {
                Text("The Free plan sends up to \(limit) types. Switch off \(excess) to continue.")
            }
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

    func body(content: Content) -> some View {
        content.sheet(item: Binding(
            get: { canPresent ? model.setupReview : nil },
            // Swiping the sheet away is Cancel.
            set: { if $0 == nil { model.dismissSetup() } }
        )) { review in
            SetupLinkReviewView(opened: review).environment(model)
        }
    }
}

extension View {
    func setupLinkReview(canPresent: Bool) -> some View {
        modifier(SetupLinkReviewModifier(canPresent: canPresent))
    }
}

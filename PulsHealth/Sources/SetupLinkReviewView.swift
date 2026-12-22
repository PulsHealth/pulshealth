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
                    header
                    noticesSection
                    dataSection
                    detailsSection
                    privacyLink
                }
                .disabled(model.isAcceptingSetup)
            }
            .contentMargins(.top, 0, for: .scrollContent)
            // The bar can end exactly where a row does, hiding that there is more.
            .scrollIndicatorsFlash(onAppear: true)
            .navigationTitle("Setup link")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(isPresented: $showsPrivacyDetails) { privacyDetails }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { model.dismissSetup() }
                        .disabled(model.isAcceptingSetup)
                }
            }
            .safeAreaInset(edge: .bottom) { continueBar }
        }
        .interactiveDismissDisabled(model.isAcceptingSetup)
    }

    // MARK: - Who asks

    private var header: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    TypeIcon(symbol: "server.rack", color: .secondary, size: .large)
                    VStack(alignment: .leading, spacing: 2) {
                        // The whole host, on as many lines as it takes: a
                        // shortened one is how a look-alike address passes.
                        Text(verbatim: review.serverLabel)
                            .font(.headline)
                            .textSelection(.enabled)
                        // Not a Label: a list spaces its icon like a row's.
                        // Only the icon is orange, which is hard to read as text.
                        Text("\(Text(Image(systemName: "exclamationmark.triangle.fill")).foregroundStyle(.orange)) \(SetupLinkReview.unverified)")
                            .font(.footnote)
                    }
                }
                Text(SetupLinkReview.title)
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
            }
            .fixedSize(horizontal: false, vertical: true)
            .listRowBackground(Color.clear)
            // The row is clipped to the section's rounded corners even with no
            // background, so the icon needs the space above it.
            .listRowInsets(EdgeInsets(top: 20, leading: 4, bottom: 4, trailing: 4))
        }
    }

    @ViewBuilder private var noticesSection: some View {
        if !review.notices.isEmpty {
            Section {
                ForEach(review.notices, id: \.self) { notice in
                    Label {
                        Text(notice).font(.subheadline)
                    } icon: {
                        if notice == SetupLinkReview.unencrypted {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        } else {
                            Image(systemName: "info.circle").foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    // MARK: - What it asks for

    private var dataSection: some View {
        Section {
            if review.items.isEmpty {
                Text("Nothing this iPhone can send.").foregroundStyle(.secondary)
            }
            ForEach(review.items) { item in
                Toggle(isOn: Binding(
                    get: { review.includes(item.id) },
                    set: { included in model.editSetup { $0.set(item.id, included: included) } }
                )) {
                    if let descriptor = HealthTypeCatalog.descriptor(for: item.id) {
                        row(TypeIcon(descriptor), item.name, item.detail)
                    }
                }
                if item.id == HealthTypeCatalog.workoutIdentifier, review.offersRoutes {
                    Toggle(isOn: Binding(
                        get: { review.includesRoutes },
                        set: { included in model.editSetup { $0.includesRoutes = included } }
                    )) {
                        row(
                            TypeIcon(symbol: "map", color: HealthTypeDescriptor.Group.workouts.color),
                            "GPS routes", "Where each workout took place, which can show where you live")
                    }
                }
            }
        } header: {
            Text("What it asks for")
        }
    }

    private func row(_ icon: TypeIcon, _ name: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - From when, and what the plan allows

    private var detailsSection: some View {
        Section {
            LabeledContent("Starts from") {
                Text(startDate, format: .dateTime.day().month(.wide).year())
            }
            if review.typesOverLimit(policy) > 0 {
                NavigationLink("See PulsHealth Pro") {
                    ProView(context: .syncTypes(review.selection.typeIdentifiers.count))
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

    // MARK: - Privacy details

    private var privacyLink: some View {
        Section {
            Button { showsPrivacyDetails = true } label: {
                Text("Privacy details").font(.footnote).frame(maxWidth: .infinity, minHeight: 44)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .accessibilityIdentifier("setupLink.privacy")
        }
        .listSectionSpacing(.compact)
    }

    private var privacyDetails: some View {
        List {
            Section {
                ForEach(review.privacyNotes, id: \.self) { Text($0) }
            }
            Section {
                Link("Privacy Policy", destination: URL(string: "https://pulshealth.com/privacy")!)
            }
        }
        .navigationTitle("Privacy details")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - Continue

    private var continueBar: some View {
        VStack(spacing: 10) {
            if let problem = model.setupProblem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(SetupLinkReview.agreement)
                .font(.footnote)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                // The bar must leave room for the list it covers.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityIdentifier("setupLink.agreement")
            Button {
                Task { await model.acceptSetup() }
            } label: {
                ZStack {
                    // The title keeps the button's size while the spinner shows.
                    Text("Continue").opacity(model.isAcceptingSetup ? 0 : 1)
                    if model.isAcceptingSetup { ProgressView() }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.isAcceptingSetup || !review.canContinue(policy))
            .accessibilityLabel("Continue")
            .accessibilityIdentifier("setupLink.continue")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        // The list runs on underneath. Without this, a tap on the sentence
        // reaches whatever has scrolled there: a switch, or a link.
        .contentShape(Rectangle())
        .onTapGesture {}
    }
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

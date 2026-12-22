import SwiftUI
import PulsHealthSync

// What the reviews of a setup link, a one-time link and a data request have in
// common: who asks, what is unusual about it, what it asks for, privacy details
// and Continue. The facts and the wording are each review's own.

/// Who asks.
struct LinkHeader: View {
    /// A link's server, or whoever a request says it is from.
    let server: String
    let title: String
    var symbol = "server.rack"
    var note: String? = nil
    /// A request's own reason, always in quotation marks: anyone can write one.
    var purpose: String? = nil
    /// The server a request sends to, when `server` is only who asks. Up here
    /// because Continue agrees to it, and the list below may be long.
    var destination: String? = nil

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    TypeIcon(symbol: symbol, color: .secondary, size: .large)
                    VStack(alignment: .leading, spacing: 2) {
                        // The whole host, on as many lines as it takes: a
                        // shortened one is how a look-alike address passes.
                        Text(verbatim: server)
                            .font(.headline)
                            .textSelection(.enabled)
                        // Not a Label: a list spaces its icon like a row's.
                        // Only the icon is orange, which is hard to read as text.
                        Text("\(Text(Image(systemName: "exclamationmark.triangle.fill")).foregroundStyle(.orange)) \(SetupLinkReview.unverified)")
                            .font(.footnote)
                    }
                }
                Text(title)
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                if let note { Text(note).foregroundStyle(.secondary) }
                if let purpose {
                    Text(verbatim: "“\(purpose)”").foregroundStyle(.secondary)
                }
                if let destination {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "server.rack").foregroundStyle(.secondary).accessibilityHidden(true)
                        Text("Goes to \(Text(verbatim: destination).bold())").textSelection(.enabled)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .listRowBackground(Color.clear)
            // The row is clipped to the section's rounded corners even with no
            // background, so the icon needs the space above it.
            .listRowInsets(EdgeInsets(top: 20, leading: 4, bottom: 4, trailing: 4))
        }
    }
}

struct LinkNotices: View {
    let notices: [String]

    var body: some View {
        if !notices.isEmpty {
            Section {
                ForEach(notices, id: \.self) { notice in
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
}

/// What it asks for, each type with its switch.
struct LinkDataSection: View {
    let review: SetupLinkReview
    let edit: @MainActor ((inout SetupLinkReview) -> Void) -> Void

    var body: some View {
        Section {
            if review.items.isEmpty {
                Text("Nothing this iPhone can send.").foregroundStyle(.secondary)
            }
            ForEach(review.items) { item in
                Toggle(isOn: Binding(
                    get: { review.includes(item.id) },
                    set: { included in edit { $0.set(item.id, included: included) } }
                )) {
                    if let descriptor = HealthTypeCatalog.descriptor(for: item.id) {
                        LinkDataRow(icon: TypeIcon(descriptor), name: item.name, detail: item.detail)
                    }
                }
                if item.id == HealthTypeCatalog.workoutIdentifier, review.offersRoutes {
                    Toggle(isOn: Binding(
                        get: { review.includesRoutes },
                        set: { included in edit { $0.includesRoutes = included } }
                    )) {
                        LinkDataRow(
                            icon: TypeIcon(symbol: "map", color: HealthTypeDescriptor.Group.workouts.color),
                            name: "GPS routes", detail: "Where each workout took place, which can show where you live")
                    }
                }
            }
        } header: {
            Text("What it asks for")
        }
    }
}

/// One thing that is asked for, and how much of it.
struct LinkDataRow: View {
    let icon: TypeIcon
    let name: String
    let detail: String?

    var body: some View {
        HStack(spacing: 12) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                if let detail { Text(detail).font(.footnote).foregroundStyle(.secondary) }
            }
        }
    }
}

/// The small link at the end of a review. What it opens is worth saying, but
/// not to everyone on the way to Continue (`linkPrivacyDetails`).
struct LinkPrivacyRow: View {
    let identifier: String
    @Binding var isPresented: Bool

    var body: some View {
        Section {
            Button { isPresented = true } label: {
                Text("Privacy details").font(.footnote).frame(maxWidth: .infinity, minHeight: 44)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .accessibilityIdentifier(identifier)
        }
        .listSectionSpacing(.compact)
    }
}

/// The page `LinkPrivacyRow` opens, in the same sheet.
struct LinkPrivacyDetails: View {
    let notes: [String]
    /// The asker's own privacy notice, when someone has checked who they are.
    var notice: (title: String, address: URL)? = nil

    var body: some View {
        List {
            Section {
                ForEach(notes, id: \.self) { Text($0) }
            }
            Section {
                if let notice { Link(notice.title, destination: notice.address) }
                Link(
                    notice == nil ? "Privacy Policy" : "PulsHealth’s privacy policy",
                    destination: URL(string: "https://pulshealth.com/privacy")!)
            }
        }
        .navigationTitle("Privacy details")
        .navigationBarTitleDisplayMode(.inline)
    }
}

extension View {
    func linkPrivacyDetails(isPresented: Binding<Bool>, notes: [String]) -> some View {
        navigationDestination(isPresented: isPresented) { LinkPrivacyDetails(notes: notes) }
    }
}

/// Why the last try changed nothing, what Continue agrees to, and Continue.
struct LinkContinueBar: View {
    /// What the person's plan does not allow, and the page about that plan.
    struct Limit {
        let notice: String
        let plan: ProContext

        /// Nil without a notice: the plan allows it.
        init?(_ notice: String?, plan: ProContext) {
            guard let notice else { return nil }
            self.notice = notice
            self.plan = plan
        }
    }

    let problem: String?
    /// What tapping the button agrees to, if it agrees to anything.
    let agreement: String?
    let isBusy: Bool
    let canContinue: Bool
    /// The prefix of the two accessibility identifiers.
    let identifier: String
    var title = "Continue"
    /// Shown instead of `agreement`, because there is nothing to agree to yet.
    var limit: Limit? = nil
    let action: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let limit {
                VStack(alignment: .leading, spacing: 8) {
                    Text(limit.notice).fixedSize(horizontal: false, vertical: true)
                    NavigationLink("See PulsHealth Pro") { ProView(context: limit.plan) }
                }
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("\(identifier).limit")
            } else if let agreement {
                Text(agreement)
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    // The bar must leave room for the list it covers.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .accessibilityIdentifier("\(identifier).agreement")
            }
            if canContinue || isBusy {
                button.filledButtonStyle()
            } else {
                button.buttonStyle(UnavailableButtonStyle())
            }
        }
        .linkBar()
    }

    private var button: some View {
        Button(action: action) {
            ZStack {
                // The title keeps the button's size while the spinner shows.
                Text(title).opacity(isBusy ? 0 : 1)
                if isBusy { ProgressView() }
            }
            .frame(maxWidth: .infinity)
        }
        .controlSize(.large)
        .disabled(isBusy || !canContinue)
        .accessibilityLabel(title)
        .accessibilityIdentifier("\(identifier).continue")
    }
}

/// A large button that cannot be used yet. iOS draws its own disabled styles
/// all but invisibly on a bar.
private struct UnavailableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.secondary)
            .frame(minHeight: 50)
            .background(Color(uiColor: .secondarySystemFill), in: shape)
    }

    /// As the filled style draws a large button.
    private var shape: AnyShape {
        if #available(iOS 26.0, *) { AnyShape(.capsule) } else { AnyShape(.rect(cornerRadius: 12)) }
    }
}

extension View {
    /// The bar under a link's screens, whatever it holds.
    func linkBar() -> some View {
        padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
            // The list runs on underneath. Without this, a tap on the bar's text
            // reaches whatever has scrolled there: a switch, or a link.
            .contentShape(Rectangle())
            .onTapGesture {}
    }
}

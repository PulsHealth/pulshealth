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

/// What whoever made the link wrote, in quotation marks: anyone can write one.
struct LinkMessage: View {
    let message: String?

    var body: some View {
        if let message { Section { Text(verbatim: "“\(message)”") } }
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
            TypeRows(items: review.items, type: \.id, name: \.name, isOn: { review.includes($0.id) }) { item in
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

/// A row for each type, or, when there are many, something shorter that leads
/// to all of them.
struct TypeRows<Item: Identifiable, Row: View>: View {
    /// More than this is a list nobody reads.
    static var longest: Int { 12 }

    let items: [Item]
    let type: (Item) -> String
    let name: (Item) -> String
    /// False for one that was switched off, so a closed category says so.
    var isOn: (Item) -> Bool = { _ in true }
    @ViewBuilder let row: (Item) -> Row

    /// The three designs to pick from; two of them go once one is picked.
    private var design: Int { UserDefaults.standard.integer(forKey: "PulsListDesign") }

    private struct Category: Identifiable {
        let group: HealthTypeDescriptor.Group
        let items: [Item]
        let types: Int
        let typesOn: Int
        var id: String { group.key }
        var count: String { (typesOn < types ? "\(typesOn) of " : "") + "\(types) \(types == 1 ? "type" : "types")" }
    }

    private var categories: [Category] {
        let byGroup = Dictionary(grouping: items) { HealthTypeCatalog.descriptor(for: type($0))?.group ?? .other }
        return HealthTypeDescriptor.Group.inOrder.compactMap { group in
            // An average and a maximum of one type are one type.
            byGroup[group].map {
                Category(group: group, items: $0, types: Set($0.map(type)).count, typesOn: Set($0.filter(isOn).map(type)).count)
            }
        }
    }

    var body: some View {
        if items.count <= Self.longest {
            ForEach(items) { row($0) }
        } else if design == 3 {
            ForEach(items.prefix(4)) { row($0) }
            NavigationLink("See all \(Set(items.map(type)).count) types") {
                List {
                    ForEach(categories) { category in
                        Section(category.group.rawValue) { ForEach(category.items) { row($0) } }
                    }
                }
                .navigationTitle("What they get")
                .navigationBarTitleDisplayMode(.inline)
            }
            .foregroundStyle(.tint)
            .accessibilityIdentifier("items.all")
        } else {
            ForEach(categories) { category in
                if category.items.count == 1 {
                    row(category.items[0])
                } else if design == 2 {
                    NavigationLink {
                        List { ForEach(category.items) { row($0) } }
                            .navigationTitle(category.group.rawValue)
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        LinkDataRow(icon: TypeIcon(category.group), name: category.group.rawValue, detail: names(category))
                    }
                    .accessibilityIdentifier("items.\(category.id)")
                } else {
                    DisclosureGroup {
                        ForEach(category.items) { row($0) }
                    } label: {
                        LinkDataRow(icon: TypeIcon(category.group), name: category.group.rawValue, detail: category.count)
                            .accessibilityElement(children: .combine)
                    }
                    .accessibilityIdentifier("items.\(category.id)")
                }
            }
        }
    }

    /// The first two by name, and how many more.
    private func names(_ category: Category) -> String {
        var seen = Set<String>()
        let names = category.items.filter { seen.insert(type($0)).inserted }.map(name)
        guard names.count > 3 else { return names.formatted(.list(type: .and)) }
        return "\(names[0]), \(names[1]) and \(names.count - 2) more"
    }
}

/// The page "Privacy details" above Continue opens, in the same sheet.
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
    let problem: String?
    /// What tapping the button agrees to, if it agrees to anything.
    let agreement: String?
    let isBusy: Bool
    let canContinue: Bool
    /// The prefix of the two accessibility identifiers.
    let identifier: String
    var title = "Continue"
    /// Opens what the agreement leaves out, right below it.
    var showDetails: (() -> Void)? = nil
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
            if let agreement {
                Text(agreement)
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    // The bar must leave room for the list it covers.
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .accessibilityIdentifier("\(identifier).agreement")
            }
            if let showDetails {
                Button(action: showDetails) {
                    Text("Privacy details").font(.footnote.weight(.semibold)).padding(.vertical, 12).contentShape(.rect)
                }
                // Tall enough to tap, without looking it.
                .padding(.vertical, -12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .disabled(isBusy)
                .accessibilityIdentifier("\(identifier).privacy")
            }
            Button(action: action) {
                ZStack {
                    // The title keeps the button's size while the spinner shows.
                    Text(title).opacity(isBusy ? 0 : 1)
                    if isBusy { ProgressView() }
                }
                .frame(maxWidth: .infinity)
            }
            .filledButtonStyle()
            .controlSize(.large)
            .disabled(isBusy || !canContinue)
            .accessibilityLabel(title)
            .accessibilityIdentifier("\(identifier).continue")
        }
        .linkBar()
    }
}

extension View {
    /// The bar under a review, whatever it holds.
    func linkBar() -> some View {
        padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            // As a view: as a style it makes a disabled button's gray invisible.
            .background { Rectangle().fill(.bar).ignoresSafeArea(edges: .bottom) }
            .overlay(alignment: .top) { Divider() }
            // The list runs on underneath. Without this, a tap on the bar's text
            // reaches whatever has scrolled there: a switch, or a link.
            .contentShape(Rectangle())
            .onTapGesture {}
    }
}

/// How a request ended, or why it has not yet: an icon, a line in large type
/// and at most one more.
struct RequestOutcomeHeader: View {
    let symbol: String
    let color: Color
    let title: String
    var detail: String? = nil

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 44))
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                if let detail { Text(detail).foregroundStyle(.secondary) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 20, leading: 4, bottom: 4, trailing: 4))
        }
    }
}

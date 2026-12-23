import SwiftUI
import PulsHealthSync

// Inviting someone to send their data to a server the person runs: the sheet
// that makes the link, and the page of someone who was invited. The server
// makes a user and a key for each (`Invitation`); the link is an ordinary setup
// link, reviewed on the other iPhone like any other (`SetupLinkReviewView`).

extension Invitation {
    /// The name the owner typed, or when they were invited.
    var title: String {
        name.isEmpty ? "Invited \(createdAt.formatted(.dateTime.day().month(.abbreviated)))" : name
    }

    var status: String {
        if stoppedAt != nil { return "Stopped" }
        guard joinedAt != nil else { return "Hasn’t joined yet" }
        return lastDataAt.map { "Last data \($0.ago)" } ?? "Joined"
    }
}

struct InvitedPersonRow: View {
    let person: Invitation

    var body: some View {
        HStack(spacing: 12) {
            TypeIcon(symbol: "person.fill", color: person.stoppedAt == nil ? .indigo : .gray)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: person.title)
                Text(person.status).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Makes a link for someone new or, with `person`, a new one for them.
struct InviteView: View {
    let server: ServerModel
    var person: Invitation?
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var selection = SetupSelection()
    @State private var usual = SetupSelection()
    /// Made by the first tap on Share Link. A second tap shares the same one,
    /// so that closing the share sheet does not invite someone twice.
    @State private var credential: InvitationCredential?
    @State private var link: URL?
    @State private var isBusy = false
    @State private var isSharing = false
    @State private var showsCode = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                if person == nil {
                    Section("Who is it for?") {
                        TextField("Name", text: $name, prompt: Text("Name (optional)"))
                            .textContentType(.name)
                            .disabled(credential != nil)
                            .accessibilityIdentifier("invite.name")
                    }
                }
                Section {
                    NavigationLink {
                        InvitedDataPicker(selection: $selection, usual: usual)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(selection == usual ? "Same as mine" : "Your choice")
                            Text(countText).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("invite.data")
                } header: {
                    Text("What they send")
                } footer: {
                    if let person, person.stoppedAt == nil, credential == nil {
                        Text("\(person.name.isEmpty ? "Their" : "\(person.name)’s") current link will stop working.")
                    }
                }
                if let host = localHost {
                    Section {
                        Label("\(host) works only on your home network.", systemImage: "wifi")
                            .font(.subheadline)
                    }
                }
            }
            .disabled(isBusy)
            .navigationTitle(person == nil ? "Invite someone" : "New link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(credential == nil ? "Cancel" : "Done") { dismiss() }.disabled(isBusy)
                }
            }
            .safeAreaInset(edge: .bottom) {
                LinkContinueBar(
                    problem: problem, agreement: nil, isBusy: isBusy, canContinue: !selection.typeIdentifiers.isEmpty,
                    identifier: "invite", title: "Share Link"
                ) { Task { await share() } }
                .background(shareSheet)
            }
            .navigationDestination(isPresented: $showsCode) {
                if let link, let code = Self.code(for: link) { InvitationCodeView(code: code) { dismiss() } }
            }
        }
        .interactiveDismissDisabled(isBusy)
        .onAppear {
            guard usual.typeIdentifiers.isEmpty else { return }
            usual = SetupSelection(configuration: server.appliedConfig)
            selection = usual
        }
    }

    private var countText: String {
        let count = selection.typeIdentifiers.count
        return "\(count) type\(count == 1 ? "" : "s")"
    }

    /// The server's host, when only a phone on the same network can reach it.
    private var localHost: String? {
        server.appliedConfig.serverURL?.host().flatMap { ServerURLValidation.isLocalNetworkHost($0) ? $0 : nil }
    }

    private func share() async {
        isBusy = true
        problem = nil
        defer { isBusy = false }
        do {
            let made: InvitationCredential
            if let credential { made = credential } else {
                made = try await server.invite(
                    name: name.trimmingCharacters(in: .whitespacesAndNewlines), renewing: person)
            }
            credential = made
            link = server.setupLink(for: made, sending: selection)
            isSharing = link != nil
        } catch {
            problem = error.localizedDescription
        }
    }

    /// There from the start, not only once there is a link: the anchor cannot
    /// present until it is on screen, and nothing would ask it again.
    private var shareSheet: some View {
        ActivitySheet(
            isPresented: $isSharing, items: link.map { [$0] } ?? [],
            activities: link.flatMap(Self.code) == nil ? [] : [ShowCodeActivity { showsCode = true }], allowsCopy: true
        ) { completed in
            if completed, !showsCode { dismiss() }
        }
    }

    /// Nil for a link too long to scan well; the link builder on the site
    /// draws the line at the same length.
    private static func code(for link: URL) -> UIImage? {
        link.absoluteString.count <= 1_000 ? RequestQRCode.image(for: link) : nil
    }
}

/// "Show QR Code" in the share sheet, for someone in the same room.
private final class ShowCodeActivity: UIActivity {
    private let show: () -> Void
    init(show: @escaping () -> Void) { self.show = show }

    override class var activityCategory: UIActivity.Category { .action }
    override var activityType: UIActivity.ActivityType? { .init("com.pulsHealth.showCode") }
    override var activityTitle: String? { "Show QR Code" }
    override var activityImage: UIImage? { UIImage(systemName: "qrcode") }
    override func canPerform(withActivityItems activityItems: [Any]) -> Bool { true }
    override func perform() {
        show()
        activityDidFinish(true)
    }
}

private struct InvitationCodeView: View {
    let code: UIImage
    let done: () -> Void

    var body: some View {
        ScrollView {
            // The image has its own quiet zone.
            Image(uiImage: code).interpolation(.none).resizable().scaledToFit()
                .frame(maxWidth: 340).clipShape(RoundedRectangle(cornerRadius: 24))
                .accessibilityLabel("Invitation QR code")
                .frame(maxWidth: .infinity).padding(20)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle("Scan with the other iPhone")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: done) } }
    }
}

/// Which types the link asks for.
private struct InvitedDataPicker: View {
    @Binding var selection: SetupSelection
    /// How the person sends each type, which is how it is asked for.
    let usual: SetupSelection
    @State private var search = ""
    /// Fixed while the page is open, so that no row moves under a finger.
    @State private var first: Set<String> = []

    private var types: [HealthTypeDescriptor] {
        let matches = HealthTypeCatalog.all.filter { search.isEmpty || $0.matchesSearch(search) }
        return matches.filter { first.contains($0.identifier) } + matches.filter { !first.contains($0.identifier) }
    }

    var body: some View {
        List(types) { type in
            let isIncluded = selection.typeIdentifiers.contains(type.identifier)
            Toggle(isOn: Binding(
                get: { isIncluded },
                set: { selection = selection.setting(type.identifier, included: $0, usual: usual) }
            )) {
                LinkDataRow(
                    icon: TypeIcon(type), name: type.displayName,
                    detail: isIncluded ? selection.detail(for: type.identifier) : nil)
            }
            if type.identifier == HealthTypeCatalog.workoutIdentifier, isIncluded {
                Toggle(isOn: Binding(
                    get: { selection.includesRoutes }, set: { selection = selection.setting(routes: $0) }
                )) {
                    LinkDataRow(
                        icon: TypeIcon(symbol: "map", color: HealthTypeDescriptor.Group.workouts.color),
                        name: "GPS routes", detail: nil)
                }
            }
        }
        .navigationTitle("What they send")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
        .onAppear { if first.isEmpty { first = selection.typeIdentifiers } }
    }
}

/// Someone who was invited: whether their data arrives, and how to end it.
struct InvitedPersonView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let userID: String
    @State private var isRenewing = false
    @State private var asksToStop = false
    @State private var isStopping = false
    @State private var problem: String?

    private var person: Invitation? { model.server.invitations.first { $0.userID == userID } }

    var body: some View {
        List {
            if let person {
                Section {
                    if let last = person.lastDataAt {
                        TimelineView(.everyMinute) { _ in LabeledContent("Last data", value: last.ago) }
                    }
                    LabeledContent(person.joinedAt == nil ? "Invited" : "Joined", value: day(person.joinedAt ?? person.createdAt))
                    if let stopped = person.stoppedAt { LabeledContent("Stopped", value: day(stopped)) }
                }
                Section {
                    Button("Send a New Link", systemImage: "link") { isRenewing = true }
                }
                if person.stoppedAt == nil {
                    Section {
                        Button(person.joinedAt == nil ? "Cancel Invitation" : "Stop Getting Their Data", role: .destructive) {
                            asksToStop = true
                        }
                    }
                }
            }
            if let problem { Section { Text(problem).foregroundStyle(.red) } }
        }
        .disabled(isStopping)
        .navigationTitle(person?.title ?? "")
        .refreshable { await model.server.refreshInvitations() }
        .sheet(isPresented: $isRenewing) { InviteView(server: model.server, person: person) }
        .alert(stopTitle, isPresented: $asksToStop) {
            Button("Stop", role: .destructive) { Task { await stop() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(person?.joinedAt == nil ? "The link stops working." : "What you already have stays on your server.")
        }
    }

    private var stopTitle: String {
        let isJoined = person?.joinedAt != nil
        guard let name = person?.name, !name.isEmpty else {
            return isJoined ? "Stop getting their data?" : "Stop this invitation?"
        }
        return isJoined ? "Stop getting \(name)’s data?" : "Stop \(name)’s invitation?"
    }

    private func day(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }

    private func stop() async {
        guard let person else { return }
        isStopping = true
        defer { isStopping = false }
        do {
            try await model.server.stopInvitation(person)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}

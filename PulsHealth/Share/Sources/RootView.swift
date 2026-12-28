import PulsHealthSync
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if let record = model.connection {
                // Its own pages each: a page of one is no page of another.
                HomeView(record: record, hasTried: model.memberships.tried.contains(record.id)).id(record.id)
            } else if model.isReady {
                NavigationStack { WelcomeView() }
            } else {
                Color(.systemGroupedBackground).ignoresSafeArea()
            }
        }
        // Built anew in another language; the page that changes it stays.
        .id(AppLanguageSwitch.shared.code)
        .sheet(isPresented: $model.showsLanguage) {
            NavigationStack {
                LanguageView().toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { model.showsLanguage = false } }
                }
            }
        }
        .memberInvitation(canPresent: true)
        // Joined just now, or a link to one that this iPhone has already.
        .onChange(of: model.memberships.pageToOpen, initial: true) { _, id in
            guard let id else { return }
            model.selectedID = id
            model.memberships.connectionToOpen = nil
        }
        .alert("Can’t open this", isPresented: Binding(
            get: { model.linkProblem != nil }, set: { if !$0 { model.linkProblem = nil } }
        )) {} message: { Text(model.linkProblem ?? "") }
    }
}

/// The first screen, and all there is until someone has an invitation.
struct WelcomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 14) {
                    Image("Mark")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 84, height: 84)
                        .accessibilityHidden(true)
                    Text("Open your invitation")
                        .font(.largeTitle.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Use the code or link you were given.")
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                CodeEntry()
                OpenInvitationList()
                VStack(spacing: 0) {
                    // For a coach or a study that found the app. The page names no
                    // price and sells nothing (App Review 3.1.1).
                    Link("Collect data from others", destination: URL(string: "https://pulshealth.com/collect-data/")!)
                        .frame(minHeight: 44)
                    Link("Privacy Policy", destination: URL(string: "https://pulshealth.com/privacy")!)
                        .frame(minHeight: 44)
                    Button { model.showsLanguage = true } label: {
                        Label(String(localized: "Language", comment: "The language the app is shown in"), systemImage: "globe")
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("welcome.language")
                }
                .font(.footnote)
            }
            .padding(.horizontal, 24)
            .padding(.top, 48)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .scrollDismissesKeyboard(.interactively)
    }
}

/// Every way to open an invitation: type the code, scan it or paste the link.
struct CodeEntry: View {
    @Environment(AppModel.self) private var model
    /// Runs before the invitation opens, for a sheet that has to go first.
    var onOpen: () -> Void = {}
    @State private var code = ""
    @State private var isScanning = false
    @State private var problem: String?
    @FocusState private var isTyping: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Large text needs the room that centering leaves empty.
        let isLarge = typeSize.isAccessibilitySize
        VStack(spacing: 14) {
            TextField("Invite code", text: $code)
                .font(.title2.weight(.semibold).monospaced())
                .multilineTextAlignment(isLarge ? .leading : .center)
                .minimumScaleFactor(0.6)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .submitLabel(.continue)
                .focused($isTyping)
                .onSubmit { open(code) }
                .padding(.vertical, 16)
                .padding(.leading, isLarge ? 16 : 52)
                .padding(.trailing, isLarge ? 84 : 52)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
                .overlay(alignment: .trailing) {
                    if code.isEmpty {
                        // The system's own button reads the clipboard only on a
                        // tap, and without a question.
                        PasteButton(payloadType: String.self) { texts in
                            Task { @MainActor in open(texts.first ?? "") }
                        }
                        .labelStyle(.iconOnly)
                        .buttonBorderShape(.circle)
                        .padding(.trailing, 10)
                    }
                }
                .accessibilityIdentifier("code.field")
                .onChange(of: code) { problem = nil }
            if let problem {
                Text(problem).font(.footnote).foregroundStyle(.red).accessibilityIdentifier("code.problem")
            }
            Button { open(code) } label: { Text("Continue").frame(maxWidth: .infinity) }
                .filledButtonStyle()
                .controlSize(.large)
                .disabled(!IncomingCode.isWhole(code))
                .accessibilityIdentifier("code.continue")
            Button { isScanning = true } label: {
                Label("Scan QR Code", systemImage: "qrcode.viewfinder")
                    .frame(maxWidth: .infinity, minHeight: 50)
                    // Gray, as a bordered button is, looks like Continue while it is off.
                    .background(Color.accentColor.opacity(0.14), in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.borderless)
        }
        .codeScanner(isPresented: $isScanning) { code in
            guard case .member(let link) = code else { return }
            open(link)
        }
    }

    private func open(_ text: String) {
        do {
            guard case .member(let link) = try IncomingCode(text) else { return }
            open(link)
        } catch { problem = error.localizedDescription }
    }

    private func open(_ link: MemberLink) {
        isTyping = false
        onOpen()
        Task { await model.open(link) }
    }
}

/// Who can be joined from here. Not on screen while nobody is listed, or
/// without an answer: the code above is the way in.
struct OpenInvitationList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var listed: [OpenInvitation] = []
    @State private var needingCode: OpenInvitation?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !listed.isEmpty {
                Text("Or find yours", comment: "Above a list of businesses and studies whose invitation can be opened")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 16)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    // By place: one business can be listed more than once.
                    ForEach(Array(listed.enumerated()), id: \.offset) { index, invitation in
                        if index > 0 { Divider().padding(.leading, 68) }
                        row(invitation).accessibilityIdentifier("open.\(index)")
                    }
                }
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20))
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active, listed.isEmpty else { return }
            listed = (try? await MembershipModel.makeClient(IncomingCode.host).openInvitations()) ?? []
        }
        .sheet(isPresented: Binding(get: { needingCode != nil }, set: { if !$0 { needingCode = nil } })) {
            if let needingCode { CodeForView(invitation: needingCode) }
        }
    }

    private func row(_ invitation: OpenInvitation) -> some View {
        let link = invitation.link(host: IncomingCode.host)
        return Button {
            if let link { Task { await model.open(link) } } else { needingCode = invitation }
        } label: {
            HStack(spacing: 14) {
                MemberLogo(business: invitation.business, side: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: invitation.business.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                    Text(verbatim: invitation.detail ?? invitation.title).font(.subheadline).foregroundStyle(.secondary)
                    if link == nil { Text("Needs a code").font(.subheadline).foregroundStyle(.secondary) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: link == nil ? "lock" : "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// The code for a business from the list.
struct CodeForView: View {
    @Environment(\.dismiss) private var dismiss
    let invitation: OpenInvitation

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 14) {
                        MemberLogo(business: invitation.business, side: 72)
                        Text(verbatim: invitation.business.name)
                            .font(.title.weight(.bold))
                            .accessibilityAddTraits(.isHeader)
                        Text("Enter the code they gave you.").foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    CodeEntry(onOpen: { dismiss() })
                }
                .padding(24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

/// Another invitation, for the few people with two.
struct AnotherCodeView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @State private var link: MemberLink?

    var body: some View {
        NavigationStack {
            ScrollView { CodeEntry(onOpen: { dismiss() }).padding(24) }
                .background(Color(.systemGroupedBackground))
                .navigationTitle("Enter another code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

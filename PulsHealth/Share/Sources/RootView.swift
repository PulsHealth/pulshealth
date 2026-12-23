import PulsHealthSync
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if let record = model.connection {
                // Its own stack each: a page of one is no page of another.
                NavigationStack { HomeView(record: record) }.id(record.id)
            } else if model.isReady {
                NavigationStack { WelcomeView() }
            } else {
                Color(.systemGroupedBackground).ignoresSafeArea()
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
                Link("Privacy Policy", destination: URL(string: "https://pulshealth.com/privacy")!)
                    .font(.footnote)
                    .frame(minHeight: 44)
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

    var body: some View {
        VStack(spacing: 14) {
            TextField("Invite code", text: $code)
                .font(.title2.weight(.semibold).monospaced())
                .multilineTextAlignment(.center)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .keyboardType(.asciiCapable)
                .submitLabel(.continue)
                .focused($isTyping)
                .onSubmit { open(code) }
                .padding(.vertical, 16)
                .padding(.horizontal, 52)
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

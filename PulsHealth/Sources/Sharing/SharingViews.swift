import SwiftUI
import PulsHealthSync

/// What a request is and when it runs, on the pages of a connection.
struct CollectionSummaryView: View {
    let request: CollectionRequest
    var body: some View {
        Section {
            Text(request.shownTitle).font(.title2.bold())
            LabeledContent("Asked by", value: DataRequest.shownName(request.organizer))
            if let purpose = DataRequest.given(request.purpose) { Text(purpose) }
        }
        Section("How it works") {
            CollectionTermsRows(request: request)
            if let contact = DataRequest.given(request.contact) { LabeledContent("Contact", value: contact) }
        }
    }
}
private extension CollectionEnrollment {
    /// The service's `status` on screen; one this version does not know as it is.
    var statusLabel: String {
        switch status {
        case "active": String(localized: "Active", comment: "Status of a connection")
        case "paused": String(localized: "Paused", comment: "Status of a connection")
        case "stopped": String(localized: "Stopped", comment: "Status of a connection: the person stopped taking part")
        case "complete": String(localized: "Complete", comment: "Status of a connection: everything was sent")
        default: status.capitalized
        }
    }
}
struct SharingDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let enrollmentID: UUID
    @State private var confirmStop = false
    @State private var confirmFinish = false
    @State private var confirmRemove = false
    var body: some View {
        List {
            if let e = model.sharing.enrollments.first(where: { $0.id == enrollmentID }) {
                CollectionSummaryView(request: e.request)
                Section("What you share") {
                    LabeledContent("Status", value: e.statusLabel)
                    // Resuming starts over from that moment, and an older
                    // request has no dates of its own.
                    if e.start != e.request.sharingStart { LabeledContent("Dates", value: e.period.text()) }
                    ForEach(e.metrics) { m in LabeledContent(m.name, value: m.detail) }
                    NavigationLink("What you agreed to") { AgreementTextView(request: e.request) }
                }
                if let notice = model.sharing.notices[e.id] { Section { Text(notice) } }
                if let problem = model.sharing.problem { Section { Text(problem).foregroundStyle(.red) } }
                if ["active", "paused"].contains(e.status) {
                    Section {
                        if e.status == "active", model.sharing.isEnabled(e.id) {
                            Button(model.sharing.running.contains(e.id) ? "Sending…" : "Send available data") { model.sharing.send(e.id) }.disabled(model.sharing.running.contains(e.id))
                            if e.request.mode == "ongoing" { Button("Pause Sharing") { Task { await model.sharing.change("pause", enrollment: e) } } }
                            else { Button("Finish This Contribution") { confirmFinish = true }.disabled(model.sharing.running.contains(e.id)) }
                        } else if e.status == "paused", e.request.mode == "ongoing" {
                            Button("Resume from Now") { Task { await model.sharing.change("resume", enrollment: e) } }
                        } else if e.status == "active" {
                            Button("Share from This iPhone Instead") { Task { await model.sharing.change("credential", enrollment: e) } }
                        }
                        Button("Withdraw", role: .destructive) { confirmStop = true }
                    }.disabled(model.sharing.busy)
                    .confirmationDialog(e.request.withdrawalQuestion, isPresented: $confirmStop, titleVisibility: .visible) {
                        Button("Withdraw", role: .destructive) { Task { await model.sharing.change("stop", enrollment: e) } }
                    } message: { Text(e.request.withdrawalNote) }
                    .confirmationDialog("Finish this contribution?", isPresented: $confirmFinish, titleVisibility: .visible) {
                        Button("Finish Contribution") { Task { await model.sharing.change("finish", enrollment: e) } }
                    } message: { Text("Anything not sent yet stays on this iPhone.") }
                }
                Section {
                    NavigationLink(e.deletionStatus == "requested" ? "Deletion requested" : e.deletionStatus == "confirmed" ? "Deletion confirmed" : "Request deletion of shared data") { ConnectionDeletionView(enrollment: e) }
                    if ["stopped", "complete"].contains(e.status), e.deletionStatus != "requested" {
                        Button("Remove from This iPhone", role: .destructive) { confirmRemove = true }
                    }
                }
                .confirmationDialog("Remove this connection from your iPhone?", isPresented: $confirmRemove, titleVisibility: .visible) {
                    Button("Remove Connection", role: .destructive) { Task { await model.sharing.removeConnection(e); if model.sharing.hiddenConnections.contains(e.id) { dismiss() } } }
                } message: { Text("Copies that were sent stay where they are.") }
            }
        }.navigationTitle("Connection").navigationBarTitleDisplayMode(.inline)
    }
}

struct ConnectionDeletionView: View {
    @Environment(AppModel.self) private var model
    let enrollment: CollectionEnrollment
    @State private var withdraw = true
    @State private var sent = false
    var body: some View {
        Form {
            LabeledContent("Recipient", value: DataRequest.shownName(enrollment.request.organizer))
            if sent || enrollment.deletionStatus == "requested" {
                Label("Waiting for confirmation", systemImage: "clock")
                Text("You asked for your data to be deleted. They have not confirmed yet.")
            } else if enrollment.deletionStatus == "confirmed" {
                Label("Deletion confirmed", systemImage: "checkmark.circle")
                Text("The data you shared was deleted. Ask about copies they downloaded.")
            } else {
                Toggle("Also stop sharing", isOn: $withdraw)
                if !withdraw { Text("Sharing continues until they confirm the deletion.").font(.footnote).foregroundStyle(.secondary) }
                Button("Request Deletion", role: .destructive) {
                    Task {
                        await model.sharing.requestDeletion(enrollment, withdraw: withdraw)
                        sent = model.sharing.enrollments.first { $0.id == enrollment.id }?.deletionStatus == "requested"
                    }
                }.disabled(model.sharing.busy)
            }
            if let contact = DataRequest.given(enrollment.request.contact) { LabeledContent("Contact", value: contact) }
            if let problem = model.sharing.problem { Text(problem).foregroundStyle(.red) }
        }.navigationTitle("Delete shared data").navigationBarTitleDisplayMode(.inline)
    }
}

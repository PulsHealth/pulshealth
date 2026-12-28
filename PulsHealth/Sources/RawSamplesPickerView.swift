import SwiftUI
import PulsHealthSync

/// Named starting selections. `common` is what the "Common Set" of
/// every picker adds and what first-run onboarding preselects, so the two
/// cannot drift apart.
enum TypePresets {
    static let common: Set<String> = [
        "HKQuantityTypeIdentifierStepCount",
        "HKQuantityTypeIdentifierHeartRate",
        "HKQuantityTypeIdentifierRestingHeartRate",
        "HKQuantityTypeIdentifierHeartRateVariabilitySDNN",
        "HKQuantityTypeIdentifierActiveEnergyBurned",
        "HKQuantityTypeIdentifierBasalEnergyBurned",
        "HKQuantityTypeIdentifierDistanceWalkingRunning",
        "HKQuantityTypeIdentifierAppleExerciseTime",
        "HKQuantityTypeIdentifierRespiratoryRate",
        "HKQuantityTypeIdentifierOxygenSaturation",
        "HKQuantityTypeIdentifierVO2Max",
        "HKQuantityTypeIdentifierBodyMass",
        "HKCategoryTypeIdentifierSleepAnalysis",
        HealthTypeCatalog.workoutIdentifier,
    ]
}

/// The bar with unapplied changes, shown on the Connections tab while the staged
/// configuration draft differs from what's applied to the engine, or while a
/// newly added server awaits its first Apply. It is the server's on screen; on
/// the list, that of any server that has something to apply. Nothing
/// chosen in the Raw Samples or Aggregates pickers, or on a type's aggregate
/// page — raw types, aggregates, workout routes — reaches the sync engine or
/// starts backfilling until they tap Apply.
struct PendingChangesBar: View {
    @Environment(AppModel.self) private var model
    let isAtList: Bool
    @State private var applying = false
    @State private var confirmsFirstSync = false
    @State private var showsReview = false
    @State private var appliesAfterReview = false

    private var server: ServerModel? {
        (isAtList ? [model.server] + model.servers : [model.server]).first(where: \.needsApply)
    }

    /// The server's name and what changed: on one line when they fit, else the
    /// name on a line of its own, so that a long one never cuts off the rest.
    @ViewBuilder private func summary(_ server: ServerModel) -> some View {
        let selected = server.config.observedTypeIdentifiers.count
        let changes = server.isSettingUpInitialSync
            ? String(localized: "\(selected) types selected", comment: "How many health data types are chosen for the first sync") : server.pendingChangesSummary
        if model.connections.isEmpty || model.connections.first === server && model.connections.count == 1 {
            Text(changes)
        } else {
            ViewThatFits(in: .horizontal) {
                Text(verbatim: "\(server.name) · \(changes)").lineLimit(1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(server.name).lineLimit(1).truncationMode(.middle)
                    Text(changes).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    var body: some View {
        Group {
            if let server {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(server.isSettingUpInitialSync ? "First sync" : "Unapplied changes")
                            .font(.headline)
                        summary(server)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // One button: discarding is on the page it opens.
                    Button {
                        model.select(server)
                        showsReview = true
                    } label: {
                        if applying {
                            ProgressView().frame(minWidth: 44)
                        } else {
                            Text("Review").frame(minWidth: 44)
                        }
                    }
                    .filledButtonStyle()
                    .disabled(applying)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
                // The bar must leave room for the list it covers.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .background(.bar)
                .overlay(alignment: .top) { Divider() }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: server?.id)
        .sheet(isPresented: $showsReview, onDismiss: {
            guard appliesAfterReview else { return }
            appliesAfterReview = false
            if model.isSettingUpInitialSync { confirmsFirstSync = true }
            else { apply() }
        }) {
            SyncChangesReviewView {
                appliesAfterReview = true
                showsReview = false
            }
        }
        .alert("Ready for your first sync?", isPresented: $confirmsFirstSync) {
            Button("Apply & Start Sync") { apply() }
            Button("Not Yet", role: .cancel) {}
        } message: {
            Text("Sending a long history can take a while. It goes fastest with PulsHealth open and your iPhone unlocked and plugged in. If it stops, it continues where it left off.")
        }
    }

    private func apply() {
        applying = true
        Task {
            if model.isSettingUpInitialSync {
                await model.applyDatabaseConfiguration()
            } else {
                await model.applyChanges()
            }
            applying = false
        }
    }
}

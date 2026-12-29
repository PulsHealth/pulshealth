import SwiftUI
import PulsHealthSync

// What the reviews of a request for a file and of an invitation to keep
// sharing have in common, beyond what every link's review has
// (`LinkReviewParts`).

extension DataRequest {
    /// Who asks, on screen. What stands in for a name nobody gave is stored in
    /// English, for whatever phone opens the request.
    static func shownName(_ name: String) -> String {
        name == noName ? String(localized: "No name given", comment: "In place of a person’s name") : name
    }
}

/// Two sentences, one after the other.
func sentences(_ first: String, _ second: String) -> String {
    String(
        localized: "\(first) \(second)",
        comment: "Two whole sentences, one after the other. Leave the space out if the language writes none between sentences.")
}

/// One type a request asks for.
struct RequestedItem: Identifiable {
    let id: String
    let type: String
    let detail: String
    /// The invitation does not work without it, so its switch stays on.
    var isNeeded = false

    var name: String { HealthTypeCatalog.localizedName(for: type) }
}

/// What it asks for, with a switch for each type. One that can't be left out
/// looks like the others and only says so when someone switches it off.
struct RequestedDataSection: View {
    let items: [RequestedItem]
    let includes: @MainActor (String) -> Bool
    let set: @MainActor (_ id: String, _ included: Bool) -> Void
    /// Whether the workouts are asked for with where they went.
    var asksForRoutes = false
    /// The type someone just tried to switch off although it is needed.
    @State private var refused: String?

    var body: some View {
        Section("What it asks for") {
            TypeRows(items: items, type: \.type, isOn: { $0.isNeeded || includes($0.id) }) { item in
                Toggle(isOn: Binding(
                    get: { item.isNeeded || includes(item.id) },
                    set: { if item.isNeeded { refused = item.id } else { set(item.id, $0) } }
                )) {
                    row(item)
                }
                .alert(
                    String(
                        localized: "\(item.name) is required",
                        comment: "Title of an alert, when someone tries to switch off a kind of health data that a request can’t do without. %@ is its name."),
                    isPresented: Binding(get: { refused == item.id }, set: { if !$0 { refused = nil } })
                ) {
                    Button("OK") {}
                }
                if item.type == HealthTypeCatalog.workoutIdentifier, asksForRoutes, includes(item.id) {
                    Toggle(isOn: Binding(
                        get: { includes(DataRequest.routes) }, set: { set(DataRequest.routes, $0) }
                    )) { LinkDataRow.routes }
                }
            }
        }
    }

    @ViewBuilder private func row(_ item: RequestedItem) -> some View {
        if let descriptor = HealthTypeCatalog.descriptor(for: item.type) {
            LinkDataRow(icon: TypeIcon(descriptor), name: item.name, detail: item.detail)
        } else {
            LinkDataRow(icon: TypeIcon(symbol: "heart", color: .secondary), name: item.name, detail: item.detail)
        }
    }
}

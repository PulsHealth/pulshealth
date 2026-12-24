import SwiftUI
import PulsHealthSync

// What the reviews of a request for a file and of an invitation to keep
// sharing have in common, beyond what every link's review has
// (`LinkReviewParts`).

/// One type a request asks for.
struct RequestedItem: Identifiable {
    let id: String
    let type: String
    let detail: String
    /// The invitation does not work without it, so it has no switch.
    var isNeeded = false

    var name: String { HealthTypeCatalog.descriptor(for: type)?.displayName ?? type }
}

/// What it asks for, with a switch for each type that may be left out.
struct RequestedDataSection: View {
    let items: [RequestedItem]
    let includes: @MainActor (String) -> Bool
    let set: @MainActor (_ id: String, _ included: Bool) -> Void

    var body: some View {
        Section("What it asks for") {
            TypeRows(items: items, type: \.type, isOn: { $0.isNeeded || includes($0.id) }) { item in
                if item.isNeeded {
                    row(item, detail: "\(item.detail), needed to join").accessibilityElement(children: .combine)
                } else {
                    Toggle(isOn: Binding(get: { includes(item.id) }, set: { set(item.id, $0) })) {
                        row(item, detail: item.detail)
                    }
                }
            }
        }
    }

    @ViewBuilder private func row(_ item: RequestedItem, detail: String) -> some View {
        if let descriptor = HealthTypeCatalog.descriptor(for: item.type) {
            LinkDataRow(icon: TypeIcon(descriptor), name: item.name, detail: detail)
        } else {
            LinkDataRow(icon: TypeIcon(symbol: "heart", color: .secondary), name: item.name, detail: detail)
        }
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

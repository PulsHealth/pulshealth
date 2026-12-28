import SwiftUI

/// The row that opens a data picker and names what is chosen in it, so that no
/// second list is needed: Export's and Request data's Raw Samples and Aggregates.
struct ChosenDataRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: String
    let names: [String]
    /// What is true of all of them: "one total a day".
    var note: String?
    let symbol: String
    let color: Color

    var body: some View {
        // The largest text sizes leave no room for a title and its state on one line.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 8))
        HStack(spacing: 14) {
            TypeIcon(symbol: symbol, color: color, size: .small)
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if !names.isEmpty {
                        Text(summary)
                            .font(.subheadline).foregroundStyle(.secondary)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if names.isEmpty { Text("Choose").foregroundStyle(.secondary) }
            }
        }
        .padding(.vertical, 2)
    }

    /// "Steps, Heart Rate, Weight and 4 more, one total a day".
    private var summary: String {
        let list = names.prefix(3).formatted(.list(type: .and, width: .narrow))
        let more = names.count - 3
        let chosen = more > 0
            ? String(localized: "\(list) and \(more) more", comment: "The first three names of a longer list, then how many others it has")
            : list
        return [chosen, note].compactMap { $0 }.formatted(.list(type: .and, width: .narrow))
    }
}

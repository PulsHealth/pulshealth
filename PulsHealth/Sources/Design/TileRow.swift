import SwiftUI

/// A Settings row: a small tinted tile and a title in the primary colour,
/// whether the row pushes a screen, opens a page or does something here.
struct TileRow: View {
    let title: String
    let symbol: String
    let color: Color
    /// A symbol at the end, where the system draws no chevron of its own.
    var trailing: String?
    /// What is set, in grey, such as a language.
    var value: String?

    var body: some View {
        HStack(spacing: 14) {
            TypeIcon(symbol: symbol, color: color, size: .small)
            Text(title).foregroundStyle(Color.primary)
            Spacer(minLength: 0)
            if let value { Text(verbatim: value).foregroundStyle(.secondary) }
            if let trailing {
                // A fixed grey: inside a Link, a hierarchical style is a
                // paler tint, not grey.
                Image(systemName: trailing)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(.tertiaryLabel))
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }
}

import SwiftUI

/// The chevron of a row that opens in place: it points where the text runs,
/// and down once open.
struct DisclosureChevron: View {
    @Environment(\.layoutDirection) private var layoutDirection
    let isOpen: Bool

    var body: some View {
        Image(systemName: "chevron.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.tertiary)
            .rotationEffect(.degrees(isOpen ? (layoutDirection == .rightToLeft ? -90 : 90) : 0))
            .accessibilityHidden(true)
    }
}

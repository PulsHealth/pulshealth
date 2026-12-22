import SwiftUI

/// A quiet ⓘ for what a card or row need not say up front: tapping it opens
/// the explanation. Prefer it to small print under the control.
struct DetailsButton<Content: View>: View {
    /// Names the button, and heads the explanation.
    let label: String
    @ViewBuilder let content: () -> Content
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Image(systemName: "info.circle").foregroundStyle(Color.accentColor)
        }
        // Borderless, or a list row takes the tap and the popover never opens.
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
        .popover(isPresented: $showing) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(label).font(.headline)
                    content()
                }
                .font(.subheadline)
                // Not the grey of a section header the button sits in.
                .foregroundStyle(Color.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .padding(.top, 8)
            }
            .frame(idealWidth: 340, idealHeight: 420)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            // Opaque: the page's bars would show through the text.
            .presentationBackground(Color(.systemBackground))
        }
    }
}

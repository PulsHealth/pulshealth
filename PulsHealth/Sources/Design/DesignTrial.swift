import PulsHealthSync
import SwiftUI

/// TRIAL BRANCH ONLY, never for main: numbered design proposals behind one
/// launch argument, so one build can be photographed before and after each.
/// `-PulsDesignTrial all`, or `-PulsDesignTrial "2,3"`. Off by default.
enum DesignTrial: Int {
    case explore = 1, typeTop, chartFirst, distribution, recording, values
    case settings, profile, export, pickers, typeSync

    var on: Bool {
        guard let text = UserDefaults.standard.string(forKey: "PulsDesignTrial") else { return false }
        return text == "all" || text.split(separator: ",").contains { Int($0) == rawValue }
    }
}

extension HealthTypeDescriptor {
    /// The unit as people say it, for display only; the wire keeps `unitString`.
    var plainUnit: String? {
        guard let unitString else { return nil }
        if unitString == "count" { return nil }
        if unitString == "count/min" { return identifier.contains("HeartRate") ? "bpm" : "per min" }
        return unitString
    }
}

/// A quiet ⓘ whose popover holds what used to be small print on the card.
struct DetailsButton<Content: View>: View {
    let label: String
    @ViewBuilder let content: () -> Content
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            Image(systemName: "info.circle").foregroundStyle(Color.accentColor)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
        .popover(isPresented: $showing) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12, content: content)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
            }
            .frame(idealWidth: 340, idealHeight: 420)
            .presentationDetents([.medium, .large])
        }
    }
}

/// A Settings row: a small tinted tile and a title in the primary colour,
/// whether the row pushes a screen, opens a page or does something here.
struct TileRow: View {
    let title: String
    let symbol: String
    let color: Color
    var trailing: String?

    var body: some View {
        HStack(spacing: 14) {
            TypeIcon(symbol: symbol, color: color, size: .small)
            Text(title).foregroundStyle(Color.primary)
            Spacer(minLength: 0)
            if let trailing {
                Image(systemName: trailing)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
    }
}

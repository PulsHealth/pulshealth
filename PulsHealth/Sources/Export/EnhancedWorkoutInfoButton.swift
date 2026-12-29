import SwiftUI

/// The ⓘ beside the switch for detailed workout data: what it adds, in a
/// popover, so the row itself stays one line.
struct EnhancedWorkoutInfoButton: View {
    let note: String
    /// Synced workouts also carry the person's age.
    var includesAge = false
    @State private var showing = false

    var body: some View {
        Button {
            showing = true
        } label: {
            Image(systemName: "info.circle")
                .foregroundStyle(Color.accentColor)
        }
        // Borderless, or the list row takes the tap and the popover never opens.
        .buttonStyle(.borderless)
        .accessibilityLabel("About heart rate, speed and laps")
        .popover(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Heart rate, speed and laps").font(.headline)
                Text("Adds what was recorded during each workout, not just its totals:")
                VStack(alignment: .leading, spacing: 8) {
                    item("waveform.path.ecg", String(localized: "Heart rate, power, cadence and speed over time"))
                    item("flag.checkered", String(localized: "Laps and segments"))
                    item("chart.bar", String(localized: "Minimum, average and maximum of each"))
                    item("figure.run", String(localized: "Each leg of a multisport workout"))
                    if includesAge { item("person", String(localized: "Your age, for heart rate zones")) }
                }
                Text(note)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(20)
            .frame(width: 320)
            .presentationCompactAdaptation(.popover)
        }
    }

    /// One bullet: the symbols differ in width, so each gets the same column.
    private func item(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 22)
            Text(text)
        }
        .font(.subheadline)
    }
}

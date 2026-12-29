import SwiftUI
import PulsHealthSync

/// How many days back an export reaches: typed, or one more and one less.
struct DaysRow: View {
    @Binding var days: Int
    /// Runs once a number is chosen, not while it is being typed: on the way
    /// to 14 there is a 1.
    let onChoose: () -> Void
    /// Empty while typing starts, with the number so far as its prompt: what
    /// is typed takes its place, wherever in the field the tap was.
    @State private var text = ""
    @FocusState private var isTyping: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric private var width = 44.0

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Text("Number of days").frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 10) {
                TextField("Number of days", text: $text, prompt: Text(verbatim: shown))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.center)
                    .focused($isTyping)
                    .frame(width: width)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 8))
                    .onTapGesture { isTyping = true }
                    .accessibilityIdentifier("export.days")
                Stepper("Number of days", value: Binding(
                    get: { days },
                    set: { days = $0; onChoose() }), in: Self.limits)
                    .labelsHidden()
                    // The keyboard's Done lies over it.
                    .opacity(isTyping ? 0 : 1)
                    .disabled(isTyping)
            }
        }
        .onAppear { text = shown }
        .onChange(of: text) {
            // Four digits at most, and any other text only until the field is left.
            if let typed = Self.number(text), typed != days { days = typed }
            if text.count > 4 { text = String(text.prefix(4)) }
        }
        .onChange(of: days) { if Self.number(text) != days { text = shown } }
        .onChange(of: isTyping) {
            text = isTyping ? "" : shown
            guard !isTyping else { return }
            onChoose()
        }
        .toolbar {
            // A number pad has no return key.
            if isTyping {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isTyping = false }
                }
            }
        }
    }

    private var shown: String { days.shown(.number.grouping(.never)) }

    static let limits = 1...9_999

    /// The number typed, in the digits of any keyboard.
    static func number(_ text: String) -> Int? {
        let digits = text.prefix(4).compactMap(\.wholeNumberValue)
        guard !digits.isEmpty, digits.count == text.prefix(4).count else { return nil }
        let number = digits.reduce(0) { $0 * 10 + $1 }
        return limits.contains(number) ? number : nil
    }
}

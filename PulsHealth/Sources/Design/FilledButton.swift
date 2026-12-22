import SwiftUI

extension View {
    /// The app's main button: white text on a filled blue. The accent colour is
    /// too light behind white text (about 3:1, less in dark mode), so the fill
    /// is a darker shade of it, at about 5:1 in both appearances. Links, icons
    /// and switches keep the accent colour.
    func filledButtonStyle() -> some View {
        buttonStyle(.borderedProminent).tint(Color("FilledButton"))
    }
}

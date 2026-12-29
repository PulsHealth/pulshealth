import PulsHealthSync
import SwiftUI

/// Tells the screens that the language changed; `AppLanguage` holds it.
@MainActor @Observable final class AppLanguageSwitch {
    static let shared = AppLanguageSwitch()
    private(set) var code = AppLanguage.code
    private(set) var choice = AppLanguage.choice
    /// Sets the reminders that iOS holds already again, in the new language.
    @ObservationIgnored var onChange: () -> Void = {}

    func choose(_ new: String?) {
        guard new != choice else { return }
        AppLanguage.choose(new)
        choice = new
        code = AppLanguage.code
        applyToWindows()
        onChange()
    }

    /// UIKit's part of a screen, such as a navigation bar, asks its window
    /// which way to run.
    func applyToWindows() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                if choice == nil {
                    window.traitOverrides.remove(UITraitLayoutDirection.self)
                } else {
                    window.traitOverrides.layoutDirection = AppLanguage.isRightToLeft ? .rightToLeft : .leftToRight
                }
            }
        }
    }
}

private struct InAppLanguage: ViewModifier {
    private var language: AppLanguageSwitch { .shared }

    func body(content: Content) -> some View {
        // Read here, so that a change comes through.
        let choice = language.choice
        content
            .transformEnvironment(\.locale) { if choice != nil { $0 = AppLanguage.locale } }
            .transformEnvironment(\.layoutDirection) {
                if choice != nil { $0 = AppLanguage.isRightToLeft ? .rightToLeft : .leftToRight }
            }
            .onAppear { language.applyToWindows() }
    }
}

extension View {
    /// Texts, dates and direction in the language on screen. For the root of an app.
    func inAppLanguage() -> some View { modifier(InAppLanguage()) }
}

/// The app's language: the iPhone's, or one of its own.
struct LanguageView: View {
    private var language: AppLanguageSwitch { .shared }

    private var codes: [String] {
        AppLanguage.available.sorted {
            AppLanguage.ownName(of: $0).localizedStandardCompare(AppLanguage.ownName(of: $1)) == .orderedAscending
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            // Built anew after a choice, the page opens where the check mark is.
            list.onAppear { if let choice = language.choice { proxy.scrollTo(choice, anchor: .center) } }
        }
    }

    private var list: some View {
        List {
            Section {
                row(
                    String(localized: "Same as iPhone", comment: "Choice of language: the one the iPhone is set to"),
                    detail: AppLanguage.ownName(of: AppLanguage.iPhoneLanguage), code: nil)
            }
            Section {
                ForEach(codes, id: \.self) { code in
                    row(AppLanguage.ownName(of: code), detail: AppLanguage.name(of: code), code: code).id(code)
                }
            }
        }
        .navigationTitle(String(localized: "Language", comment: "The language the app is shown in"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, detail: String, code: String?) -> some View {
        let isChosen = language.choice == code
        return Button { language.choose(code) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: title).foregroundStyle(Color.primary)
                    Text(verbatim: detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if isChosen {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? [.isSelected] : [])
        .accessibilityIdentifier("language.\(code ?? "iPhone")")
    }
}

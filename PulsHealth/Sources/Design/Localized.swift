import Foundation
import PulsHealthSync

// The apps' own `String(localized:)`, in the language on screen
// (`AppLanguage`). The compiler prefers these to Foundation's, which knows only
// the iPhone's language. A form of the call that is not here would still reach
// Foundation's, so `scripts/check-strings.py` refuses it. A text with a key of
// its own is a `LocalizedStringResource("key", defaultValue: …)` inside.

extension String {
    init(localized value: String.LocalizationValue, comment: StaticString? = nil) {
        self = AppLanguage.string(value)
    }

    init(localized resource: LocalizedStringResource) { self = AppLanguage.string(resource) }
}

import Foundation

// Texts for the screen follow the phone's language: `String(localized:bundle:)`
// with `.module` here in the package. What leaves the screen does not: CSV and
// file names, everything a server receives, and the event and wake logs stay
// English, whatever the phone speaks.

public extension LocalizedStringResource {
    /// The English text, for a log or anything else a person at another desk reads.
    var english: String {
        var copy = self
        copy.locale = Locale(identifier: "en_US")
        return String(localized: copy)
    }

    /// Text that is no key of ours: a server's own words, or one already in
    /// the phone's language.
    static func verbatim(_ text: String) -> LocalizedStringResource {
        var value = String.LocalizationValue.StringInterpolation(literalCapacity: 0, interpolationCount: 1)
        value.appendInterpolation(text)
        return LocalizedStringResource(String.LocalizationValue(stringInterpolation: value))
    }
}

extension LocalizedStringResource.BundleDescription {
    /// This package's own catalog.
    static let package = LocalizedStringResource.BundleDescription.atURL(Bundle.module.bundleURL)
}

/// An error that is shown in the phone's language and logged in English.
public protocol LocalizedFailure: LocalizedError {
    var text: LocalizedStringResource { get }
    /// `text` for a log, where it holds something that is translated itself,
    /// such as a type's name.
    var logText: LocalizedStringResource { get }
}

public extension LocalizedFailure {
    var errorDescription: String? { String(localized: text) }
    var logText: LocalizedStringResource { text }
}

public extension Error {
    /// `localizedDescription`, in English where the text is ours. The system's
    /// own errors come in the phone's language only.
    var logDescription: String {
        (self as? any LocalizedFailure)?.logText.english ?? localizedDescription
    }
}

/// What health data types, their groups and their recorded values are called on
/// screen, from `HealthTypes.xcstrings`. Its English is written from the places
/// that hold it already (`scripts/gen-health-type-strings.py`).
public enum HealthTypeText {
    public enum Kind: String, Sendable {
        case name, title, desc, group, value, valuedesc
    }

    /// `english` when the table has no such text.
    public static func text(_ kind: Kind, _ key: String, english: String) -> String {
        Bundle.module.localizedString(forKey: "\(kind.rawValue).\(key)", value: english, table: "HealthTypes")
    }
}

public extension HealthTypeDescriptor {
    /// The type's name on screen, in the phone's language. `displayName` stays
    /// English: it names CSV files and is published in `catalog.json`.
    var localizedName: String { HealthTypeText.text(.name, identifier, english: displayName) }
}

public extension HealthTypeCatalog {
    /// The name on screen for an identifier; one the catalog does not know
    /// stays as it is.
    static func localizedName(for identifier: String) -> String {
        descriptor(for: identifier)?.localizedName ?? identifier
    }
}

public extension HealthTypeDescriptor.Group {
    /// The group's name on screen; the raw value is its English one.
    var localizedName: String { HealthTypeText.text(.group, key, english: rawValue) }
}

/// How a label such as "Daily total" goes into the middle of a text. Only
/// English needs its letters changed for that; a translation says in its own
/// sentence what to do with the label, in quotation marks if grammar asks.
public extension String {
    /// The language this app is showing, which can differ from the phone's.
    fileprivate static var language: String {
        Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en").language.languageCode?.identifier ?? "en"
    }

    /// "daily total" from "Daily total". German writes its nouns with a capital
    /// anywhere, so there it stays.
    var lowercasedFirst: String {
        Self.language == "de" ? self : prefix(1).lowercased(with: .current) + dropFirst()
    }

    /// "Every reading" from "every reading".
    internal var uppercasedFirst: String { prefix(1).uppercased(with: .current) + dropFirst() }

    /// "a daily total", "an hourly average"; the label itself in any other language.
    var withArticle: String {
        guard Self.language == "en" else { return self }
        let label = lowercasedFirst
        let silentH = label.hasPrefix("hour")
        let vowel = label.first.map { "aeiou".contains($0) } ?? false
        return (vowel || silentH ? "an " : "a ") + label
    }
}

public extension Sequence<String> {
    /// "Running, today at 8:12 AM, 31 min": facts side by side. A list style
    /// would put an "and" before the last one in most languages.
    var joinedByCommas: String {
        let comma = switch String.language {
        case "ar": "، "
        case "ja": "、"
        case "zh": "，"
        default: ", "
        }
        return joined(separator: comma)
    }
}

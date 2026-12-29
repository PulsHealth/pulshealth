import Foundation
import os

/// The language the app shows: the iPhone's, or one the person chose in the app.
///
/// Every text of ours is looked up through `string`, and every date and number
/// on screen is written with `locale`, so a choice counts at once. It is a
/// setting of this app's own; the iPhone's (Settings → Apps → the app →
/// Language) stays as it is and wins when it is changed later.
public enum AppLanguage {
    /// What is saved, and the rule that decides about it.
    struct Choice: Equatable, Sendable {
        var code: String
        /// What iOS showed the app in when `code` was chosen.
        var iPhoneLanguage: String?

        /// Nil when the choice no longer counts: the app doesn't speak the
        /// language, or the person has since chosen another one in the
        /// iPhone's Settings.
        func valid(iPhoneLanguage now: String, available: [String]) -> Choice? {
            guard available.contains(code) else { return nil }
            if let iPhoneLanguage, iPhoneLanguage != now { return nil }
            return self
        }
    }

    static let choiceKey = "language.choice"
    static let iPhoneLanguageKey = "language.iPhoneLanguageThen"

    private static let state = OSAllocatedUnfairLock(initialState: load(from: .standard))

    /// A choice for one task and what it starts, for the tests: those of other
    /// languages run beside those that expect English.
    @TaskLocal static var testChoice: String?

    static func load(from defaults: UserDefaults) -> Choice? {
        guard let code = defaults.string(forKey: choiceKey) else { return nil }
        let saved = Choice(code: code, iPhoneLanguage: defaults.string(forKey: iPhoneLanguageKey))
        if let valid = saved.valid(iPhoneLanguage: iPhoneLanguage, available: available) { return valid }
        save(nil, in: defaults)
        return nil
    }

    static func save(_ choice: Choice?, in defaults: UserDefaults) {
        defaults.set(choice?.code, forKey: choiceKey)
        defaults.set(choice?.iPhoneLanguage, forKey: iPhoneLanguageKey)
    }

    /// The language chosen in the app, or nil for the same as the iPhone.
    public static var choice: String? { testChoice ?? state.withLock { $0?.code } }

    public static func choose(_ code: String?) {
        let new = code.map { Choice(code: $0, iPhoneLanguage: iPhoneLanguage) }
        save(new, in: .standard)
        state.withLock { $0 = new }
    }

    /// The language iOS picks for this app, from the iPhone's settings.
    public static var iPhoneLanguage: String { Bundle.main.preferredLocalizations.first ?? "en" }

    /// The language on screen.
    public static var code: String { choice ?? iPhoneLanguage }

    /// Every language the app speaks.
    public static var available: [String] { Bundle.main.localizations.filter { $0 != "Base" } }

    /// For dates, numbers and lists on screen.
    public static var locale: Locale { choice.map { locale(for: $0, on: .current) } ?? .current }

    public static var isRightToLeft: Bool { Locale.Language(identifier: code).characterDirection == .rightToLeft }

    /// `code` with everything else the person set up on the iPhone: its region,
    /// clock, units and calendar. The digits are the language's own, unless the
    /// iPhone was told which ones to use.
    static func locale(for code: String, on iPhone: Locale) -> Locale {
        var parts = Locale.Components(locale: iPhone)
        let digits = parts.numberingSystem
        parts.languageComponents = Locale.Language.Components(identifier: code)
        parts.languageComponents.region = iPhone.region ?? parts.languageComponents.region
        parts.hourCycle = iPhone.hourCycle
        parts.measurementSystem = iPhone.measurementSystem
        parts.calendar = iPhone.calendar.identifier
        parts.numberingSystem = digits
        return Locale(components: parts)
    }

    /// "Deutsch" for "de".
    public static func ownName(of code: String) -> String { name(of: code, in: Locale(identifier: code)) }

    /// "German" for "de", in the language on screen.
    public static func name(of code: String) -> String { name(of: code, in: locale) }

    private static func name(of code: String, in locale: Locale) -> String {
        let name = locale.localizedString(forIdentifier: code) ?? code
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }

    // MARK: Texts

    public static func string(_ value: String.LocalizationValue, bundle: Bundle = .main) -> String {
        let resource = LocalizedStringResource(value, table: nil, locale: locale, bundle: .atURL(bundle.bundleURL), comment: nil)
        let text = choice == nil
            ? String(localized: value, table: nil, bundle: bundle, locale: .current, comment: nil)
            : string(resource, in: locale)
        return hasOnlyOurDigits(resource.key) ? digits(in: text) : text
    }

    public static func string(_ resource: LocalizedStringResource) -> String {
        let text = choice == nil ? String(localized: resource, options: .init()) : string(resource, in: locale)
        return hasOnlyOurDigits(resource.key) ? digits(in: text) : text
    }

    static func string(_ resource: LocalizedStringResource, in locale: Locale) -> String {
        var copy = resource
        copy.locale = locale
        return String(localized: copy, options: .init())
    }

    /// Whether every digit of a text is a number we typed: nothing is inserted,
    /// such as a name, and it is no web address.
    static func hasOnlyOurDigits(_ key: String) -> Bool { !key.contains("%") && !key.contains("://") }

    /// `text`, whose numbers are typed into the sentence, with the digits of
    /// `locale`, as the numbers around it have them: "آخر ٣٠ يومًا" in Saudi Arabia.
    static func digits(in text: String, locale: Locale = AppLanguage.locale) -> String {
        guard text.contains(where: { $0.isASCII && $0.isNumber }) else { return text }
        let format = IntegerFormatStyle<Int>(locale: locale)
        let digits = (0...9).map { format.format($0) }
        guard digits[0] != "0" else { return text }
        let characters = Array(text)
        func isDigit(_ index: Int) -> Bool { characters.indices.contains(index) && characters[index].isASCII && characters[index].isNumber }
        return characters.indices.map { index in
            if isDigit(index), let value = characters[index].wholeNumberValue { return digits[value] }
            // "1,000,000"
            if characters[index] == ",", isDigit(index - 1), isDigit(index + 1) { return locale.groupingSeparator ?? "," }
            return String(characters[index])
        }.joined()
    }

    /// A text by a key that is only known at run time.
    static func string(forKey key: String, value: String, table: String, bundle: Bundle) -> String {
        (choice.flatMap { bundle.path(forResource: $0, ofType: "lproj") }.flatMap(Bundle.init(path:)) ?? bundle)
            .localizedString(forKey: key, value: value, table: table)
    }
}

// The module's own `String(localized:)`, which the compiler prefers to
// Foundation's: that one knows only the iPhone's language. Each app has the
// same in Localized.swift; `scripts/check-strings.py` refuses a form that
// neither has.
extension String {
    init(localized value: String.LocalizationValue, bundle: Bundle, comment: StaticString? = nil) {
        self = AppLanguage.string(value, bundle: bundle)
    }

    init(localized resource: LocalizedStringResource) { self = AppLanguage.string(resource) }
}

public extension String {
    /// For a text of ours that has both a typed number and something inserted.
    /// One without an insertion has these digits already.
    var withLocalDigits: String { AppLanguage.digits(in: self) }
}

// MARK: - Dates and numbers

// `formatted` for the screen, in the language on screen. A log or a file has
// `formatted` with a locale of its own.

public extension BinaryInteger {
    func shown() -> String { IntegerFormatStyle<Self>(locale: AppLanguage.locale).format(self) }
    func shown<F: Foundation.FormatStyle>(_ style: F) -> F.FormatOutput where F.FormatInput == Self {
        style.locale(AppLanguage.locale).format(self)
    }
}

public extension BinaryFloatingPoint {
    func shown() -> String { FloatingPointFormatStyle<Self>(locale: AppLanguage.locale).format(self) }
    func shown<F: Foundation.FormatStyle>(_ style: F) -> F.FormatOutput where F.FormatInput == Self {
        style.locale(AppLanguage.locale).format(self)
    }
}

public extension Date {
    func shown(date: Date.FormatStyle.DateStyle = .numeric, time: Date.FormatStyle.TimeStyle = .shortened) -> String {
        shown(Date.FormatStyle(date: date, time: time))
    }
    func shown<F: Foundation.FormatStyle>(_ style: F) -> F.FormatOutput where F.FormatInput == Date {
        style.locale(AppLanguage.locale).format(self)
    }
}

public extension Range<Date> {
    func shown(_ style: Date.IntervalFormatStyle) -> String { style.locale(AppLanguage.locale).format(self) }
}

public extension Duration {
    func shown<F: Foundation.FormatStyle>(_ style: F) -> F.FormatOutput where F.FormatInput == Duration {
        style.locale(AppLanguage.locale).format(self)
    }
}

public extension Sequence<String> {
    /// "Sleep and Steps"
    var joinedByAnd: String {
        Array(self).formatted(.list(type: .and).locale(AppLanguage.locale))
    }
}

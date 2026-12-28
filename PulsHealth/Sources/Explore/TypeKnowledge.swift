import Foundation
import PulsHealthSync

/// One knowledge-base article, decoded from the bundled `knowledge.json`
/// (rendered by `scripts/gen-knowledge-json.py` from `knowledge-base/`).
///
/// Only the fields the type page shows are modelled (the generator also
/// writes a name, a description, a typical range and a default unit, and
/// decoding ignores them), and every one is optional because it writes
/// `null` for anything a YAML file leaves out; a missing article must never
/// take the page down with it.
struct TypeKnowledge: Decodable, Sendable {
    struct CategoryValue: Decodable, Sendable {
        var value: Int?
        var name: String?
        var description: String?
    }

    var identifier: String?
    var categoryValues: [CategoryValue]?

    enum CodingKeys: String, CodingKey {
        case identifier
        case categoryValues = "category_values"
    }

    /// A recorded value's name on screen, in the phone's language.
    static func valueName(_ name: String) -> String {
        HealthTypeText.text(.value, name, english: humanize(name))
    }

    /// The enum name as English words: `asleepCore` → "Asleep core", `asleepREM` →
    /// "Asleep REM", `notPresent` → "Not present". The names are the
    /// `HKCategoryValue…` cases minus their prefix.
    /// A workout's name has underscores instead: `core_training` → "Core
    /// Training", in the capitals Apple gives an activity.
    static func humanize(_ name: String) -> String {
        if name == "hiit" { return "HIIT" }
        if name.contains("_") {
            return name.split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        }
        var words: [String] = []
        var current = ""
        let characters = Array(name)
        for (index, character) in characters.enumerated() {
            if character.isUppercase, !current.isEmpty {
                let previous = characters[index - 1]
                let next = index + 1 < characters.count ? characters[index + 1] : nil
                // A boundary before a capital that follows a lowercase letter
                // ("asleep|Core"), or that starts a word after an acronym
                // ("REM|Sleep") — never inside the acronym itself.
                if previous.isLowercase || previous.isNumber || (next?.isLowercase ?? false) {
                    words.append(current)
                    current = ""
                }
            }
            current.append(character)
        }
        if !current.isEmpty { words.append(current) }
        let joined = words.joined(separator: " ")
        guard let first = joined.first else { return name }
        return first.uppercased() + joined.dropFirst()
    }
}

extension TypeKnowledge.CategoryValue {
    /// `name` as words, or the raw value when the article has no name.
    var displayName: String {
        if let name, !name.isEmpty { return TypeKnowledge.valueName(name) }
        return value.map(TypeKnowledge.unnamed) ?? String(localized: "Unnamed value", comment: "A recorded value that Health gives no name")
    }

    /// `description` in the phone's language.
    var localizedDescription: String? {
        description.map { HealthTypeText.text(.valuedesc, $0, english: $0) }
    }
}

extension TypeKnowledge {
    /// A value known by its number only.
    static func unnamed(_ value: Int) -> String {
        String(localized: "Value \(String(value))", comment: "A recorded value without a name: its number")
    }

    /// Reuse the bundled category vocabulary for CSV; keep unknown values numeric.
    static var exportCategoryLabels: [String: [Int: String]] {
        articles.mapValues { article in
            var labels: [Int: String] = [:]
            for entry in article.categoryValues ?? [] {
                if let value = entry.value, let name = entry.name { labels[value] = name }
            }
            return labels
        }
    }

    // MARK: - Lookup

    /// The article for a catalog identifier, or nil when the knowledge base
    /// has none.
    static func article(for identifier: String) -> TypeKnowledge? {
        articles[identifier]
    }

    /// Kick off the one-time decode away from the main actor so the first
    /// type page does not pay for it.
    static func preload() {
        Task.detached(priority: .utility) { _ = articles }
    }

    /// Decoded once; ~150 KB of JSON, so the first access is the slow one and
    /// `preload` moves it off the screen's path.
    private static let articles: [String: TypeKnowledge] = {
        guard let url = Bundle.main.url(forResource: "knowledge", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              var decoded = try? JSONDecoder().decode([String: TypeKnowledge].self, from: data)
        else { return [:] }
        for (identifier, twin) in sameValues where decoded[identifier] == nil {
            decoded[identifier] = TypeKnowledge(
                identifier: identifier, categoryValues: decoded[twin]?.categoryValues)
        }
        decoded[menopausalState] = decoded[menopausalState] ?? TypeKnowledge(
            identifier: menopausalState,
            categoryValues: [(1, "menopause"), (2, "perimenopause"), (3, "none")].map {
                CategoryValue(value: $0.0, name: $0.1)
            })
        return decoded
    }()

    /// Category types the knowledge base has no article for yet, with one
    /// whose values are the same HealthKit enumeration, so the page and the
    /// CSV name them instead of printing numbers.
    private static let sameValues = [
        "BreastPain": "Headache", "Fainting": "Headache", "LossOfSmell": "Headache",
        "LossOfTaste": "Headache", "MemoryLapse": "Headache", "VaginalDryness": "Headache",
        "BleedingDuringPregnancy": "MenstrualFlow", "BleedingAfterPregnancy": "MenstrualFlow",
        "BleedingAfterMenopause": "MenstrualFlow", "HypertensionEvent": "HighHeartRateEvent",
        "SleepApneaEvent": "HighHeartRateEvent",
    ].reduce(into: [String: String]()) {
        $0["HKCategoryTypeIdentifier" + $1.key] = "HKCategoryTypeIdentifier" + $1.value
    }

    private static let menopausalState = "HKCategoryTypeIdentifierMenopausalState"
}

import Foundation

/// Words a link carries from whoever made it, made safe to show.
public enum LinkText {
    /// In Unicode scalars, so that a letter under a pile of accents counts for
    /// each of them.
    public static let nameLimit = 60
    public static let messageLimit = 300

    /// `text` on one line, without the characters that have no shape of their
    /// own: one of those can turn the text around it, or make two names look
    /// the same. Nil when nothing is left.
    public static func line(_ text: String?, limit: Int) -> String? {
        guard let text else { return nil }
        var kept = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace || scalar.properties.generalCategory == .control {
                kept.append(" ")
                continue
            }
            switch scalar.properties.generalCategory {
            case .format, .privateUse, .surrogate, .unassigned: continue
            default: kept.append(scalar)
            }
        }
        let line = String(kept).split(separator: " ").joined(separator: " ")
        let short = String(String.UnicodeScalarView(line.unicodeScalars.prefix(limit)))
            .trimmingCharacters(in: .whitespaces)
        return short.isEmpty ? nil : short
    }
}

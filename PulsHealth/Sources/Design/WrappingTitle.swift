import PulsHealthSync
import SwiftUI

extension View {
    /// A large title that takes a second line, or a third, when it does not fit,
    /// where iOS lets an app draw it (iOS 26). A title that fits is iOS's own.
    func wrappingTitle(_ title: String) -> some View { modifier(WrappingTitle(title: title)) }
}

struct WrappingTitle: ViewModifier {
    let title: String
    @State private var width: CGFloat = 0

    /// What iOS leaves for a title between its margins, which are wider on the
    /// large iPhones and on iPad.
    private static func room(_ width: CGFloat) -> CGFloat { width - (width < 414 ? 32 : 40) }

    /// Whether iOS would cut the title off, at the text size the person chose. iOS first moves the
    /// letters a little closer together, and a title that then fits is left alone.
    static func isLong(_ title: String, width: CGFloat) -> Bool {
        guard width > 32 else { return false }
        let size = UIFont.preferredFont(forTextStyle: .largeTitle).pointSize
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.allowsDefaultTighteningForTruncation = true
        let text = NSTextStorage(string: title, attributes: [.font: UIFont.systemFont(ofSize: size, weight: .bold), .paragraphStyle: style])
        let line = NSTextContainer(size: CGSize(width: room(width), height: .greatestFiniteMagnitude))
        line.lineFragmentPadding = 0
        line.maximumNumberOfLines = 1
        line.lineBreakMode = .byTruncatingTail
        let layout = NSLayoutManager()
        layout.addTextContainer(line)
        text.addLayoutManager(layout)
        layout.ensureLayout(for: line)
        return layout.numberOfGlyphs > 0 && layout.truncatedGlyphRange(inLineFragmentForGlyphAt: 0).location != NSNotFound
    }

    /// A percent sign at the end stays on the line of the word before it, and a
    /// number with its unit: "(1 min)". Only for the eye: the name itself doesn't
    /// change.
    static func shown(_ title: String) -> String {
        let title = title.replacing(/\((\d+) (\p{L}+\.?)\)/) { "(\($0.1)\u{00A0}\($0.2))" }
        guard let space = title.lastIndex(of: " "), ["%", "(%)"].contains(title[title.index(after: space)...]) else { return title }
        return title.replacingCharacters(in: space...space, with: "\u{00A0}")
    }

    /// Where a word is best broken, for those iOS would break elsewhere.
    private static let compounds = [
        "Radfahr-geschwindigkeit", "Schwangerschafts-blutung", "Schwangerschafts-testergebnis", "Menstruations-blutung",
        "Geräusch-reduzierung", "Stimmungs-schwankungen", "Lichaams-temperatuur", "Stemmings-wisselingen", "wintersport-afdalingen",
        "Моно-ненасыщенные", "Поли-ненасыщенные", "кардио-выносливость", "кардио-выносливости",
    ].map { $0.split(separator: "-").map(String.init) }

    /// `title` as it is drawn in `language`. A word too wide for a line of its own
    /// is hyphenated where that language allows it, as near its middle as possible,
    /// so that a compound breaks between its parts rather than anywhere. (With a
    /// soft hyphen iOS still picks a place of its own in some languages.)
    static func shown(_ title: String, width: CGFloat, language: String) -> String {
        let title = shown(title), locale = Locale(identifier: language)
        guard width > 32, locale.language.languageCode != .english,
              CFStringIsHyphenationAvailableForLocale(locale as CFLocale) else { return title }
        let size = UIFont.preferredFont(forTextStyle: .largeTitle).pointSize
        let font = UIFont.systemFont(ofSize: size, weight: .bold)
        func fits(_ text: String) -> Bool { (text as NSString).size(withAttributes: [.font: font]).width <= room(width) }

        func broken(_ word: String) -> String {
            guard !fits(word) else { return word }
            let text = word as NSString
            if let first = compounds.first(where: { $0.joined().lowercased() == word.lowercased() })?[0] {
                let place = (first as NSString).length
                if fits(text.substring(to: place) + "-"), fits(text.substring(from: place)) {
                    return text.substring(to: place) + "-\n" + text.substring(from: place)
                }
            }
            var breaks: [Int] = [], end = text.length
            while true {
                let next = CFStringGetHyphenationLocationBeforeIndex(
                    word as CFString, end, CFRange(location: 0, length: text.length), 0, locale as CFLocale, nil)
                guard next > 0, next < end else { break }
                breaks.append(next)
                end = next
            }
            breaks.removeAll { !fits(text.substring(to: $0) + "-") }
            let halves = breaks.filter { fits(text.substring(from: $0)) }
            // More than two parts are only needed at a very large text size.
            guard let place = halves.min(by: { abs(2 * $0 - text.length) < abs(2 * $1 - text.length) }) ?? breaks.max() else { return word }
            return text.substring(to: place) + "-\n" + broken(text.substring(from: place))
        }

        // A line can already end after a space, a hyphen or a slash.
        var result = "", word = ""
        for character in title {
            if character.isLetter { word.append(character); continue }
            result += broken(word) + String(character)
            word = ""
        }
        return result + broken(word)
    }

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .keepsLargeTitle()
            .toolbar {
                if #available(iOS 26.0, *), Self.isLong(title, width: width) {
                    ToolbarItem(placement: .largeTitle) {
                        Text(Self.shown(title, width: width, language: AppLanguage.code)).font(.largeTitle.bold()).lineLimit(4)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityLabel(title)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

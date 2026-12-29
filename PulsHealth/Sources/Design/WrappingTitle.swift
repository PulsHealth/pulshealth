import SwiftUI

extension View {
    /// A large title that takes a second line, or a third, when it does not fit,
    /// where iOS lets an app draw it (iOS 26). A title that fits is iOS's own.
    func wrappingTitle(_ title: String) -> some View { modifier(WrappingTitle(title: title)) }
}

struct WrappingTitle: ViewModifier {
    let title: String
    @State private var width: CGFloat = 0

    /// Whether iOS would cut the title off, with its margin of 16 points on
    /// both sides, at the text size the person chose. iOS first moves the
    /// letters a little closer together, and a title that then fits is left alone.
    static func isLong(_ title: String, width: CGFloat) -> Bool {
        guard width > 32 else { return false }
        let size = UIFont.preferredFont(forTextStyle: .largeTitle).pointSize
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.allowsDefaultTighteningForTruncation = true
        let text = NSTextStorage(string: title, attributes: [.font: UIFont.systemFont(ofSize: size, weight: .bold), .paragraphStyle: style])
        let line = NSTextContainer(size: CGSize(width: width - 32, height: .greatestFiniteMagnitude))
        line.lineFragmentPadding = 0
        line.maximumNumberOfLines = 1
        line.lineBreakMode = .byTruncatingTail
        let layout = NSLayoutManager()
        layout.addTextContainer(line)
        text.addLayoutManager(layout)
        layout.ensureLayout(for: line)
        return layout.numberOfGlyphs > 0 && layout.truncatedGlyphRange(inLineFragmentForGlyphAt: 0).location != NSNotFound
    }

    /// A percent sign at the end stays on the line of the word before it. Only
    /// for the eye: the name itself doesn't change.
    static func shown(_ title: String) -> String {
        guard let space = title.lastIndex(of: " "), ["%", "(%)"].contains(title[title.index(after: space)...]) else { return title }
        return title.replacingCharacters(in: space...space, with: "\u{00A0}")
    }

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .toolbar {
                if #available(iOS 26.0, *), Self.isLong(title, width: width) {
                    ToolbarItem(placement: .largeTitle) {
                        Text(Self.shown(title)).font(.largeTitle.bold()).lineLimit(3)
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

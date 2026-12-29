import SwiftUI

extension View {
    /// A large title that takes a second line when it does not fit on one,
    /// where iOS lets an app draw it (iOS 26). A title that fits is iOS's own.
    func wrappingTitle(_ title: String) -> some View { modifier(WrappingTitle(title: title)) }
}

struct WrappingTitle: ViewModifier {
    let title: String
    @State private var width: CGFloat = 0

    /// Whether iOS would cut the title off, with its margin of 16 points on
    /// both sides, at the text size the person chose.
    static func isLong(_ title: String, width: CGFloat) -> Bool {
        guard width > 0 else { return false }
        let size = UIFont.preferredFont(forTextStyle: .largeTitle).pointSize
        let font = UIFont.systemFont(ofSize: size, weight: .bold)
        return (title as NSString).size(withAttributes: [.font: font]).width > width - 32
    }

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .toolbar {
                if #available(iOS 26.0, *), Self.isLong(title, width: width) {
                    ToolbarItem(placement: .largeTitle) {
                        Text(title).font(.largeTitle.bold()).lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

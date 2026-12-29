import SwiftUI
import XCTest
@testable import PulsHealth

/// A mark below a letter makes iOS draw every large title on a taller line, from
/// the first such title on. The page that brings it must still open with its
/// large title. Everything is in one test because iOS changes only once per run.
@MainActor
final class LargeTitleTests: XCTestCase {
    @Observable final class Pages { var path: [String] = [] }

    struct Stack: View {
        @Bindable var pages: Pages
        var body: some View {
            NavigationStack(path: $pages.path) {
                ConnectionPage { Text(verbatim: "First") }.wrappingTitle("Export")
                    .navigationDestination(for: String.self) { title in
                        ConnectionPage { Text(verbatim: "Second") }.wrappingTitle(title)
                    }
            }
        }
    }

    func testAPageKeepsItsLargeTitleWhenTheLineGrows() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let pages = Pages(), window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Stack(pages: pages))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        func height() async throws -> CGFloat {
            try await Task.sleep(for: .seconds(1.5))
            return try XCTUnwrap(Self.bar(in: window)).frame.height
        }
        let large = try await height()
        for title in ["Heart Rate", "Tętno", "Biriyle paylaş", "المشاركة مع شخص ما"] {
            pages.path = [title]
            let opened = try await height()
            XCTAssertGreaterThanOrEqual(opened, large, title)
            pages.path = []
            let back = try await height()
            XCTAssertGreaterThanOrEqual(back, large, "Back from \(title)")
        }
    }

    func testWhichTitlesNeedATallerLine() {
        for title in ["Tętno", "Biriyle paylaş", "Dışa Aktar", "Français", "استكشاف"] { XCTAssertTrue(LargeTitleKeeper.isTall(title), title) }
        for title in ["Share with someone", "Bağlantı ekle", "Й", "Ї", "Größe", "שיתוף", "共有", "공유"] { XCTAssertFalse(LargeTitleKeeper.isTall(title), title) }
    }

    private static func bar(in view: UIView) -> UINavigationBar? {
        view as? UINavigationBar ?? view.subviews.lazy.compactMap { bar(in: $0) }.first
    }
}

import SwiftUI

extension View {
    /// Brings the large title back when iOS lost it while the page opened. For
    /// every page with a large title that a translation can write with a mark
    /// below a letter; `wrappingTitle` includes it.
    ///
    /// The first title with such a mark ("Tętno", "Dışa Aktar", anything in
    /// Arabic) makes iOS give all large titles a taller line. The bar then grows
    /// under a page already in place, which iOS takes for a page that was
    /// scrolled: it shows the small title, or on iPad none. An app that never
    /// shows such a title, as in English, is left alone, and so is a page the
    /// person scrolled.
    func keepsLargeTitle() -> some View { background(LargeTitleKeeper().accessibilityHidden(true)) }
}

struct LargeTitleKeeper: UIViewControllerRepresentable {
    /// Whether a letter reaches beyond the line iOS plans for.
    static func isTall(_ title: String) -> Bool {
        let label = UILabel()
        label.font = .systemFont(ofSize: UIFont.preferredFont(forTextStyle: .largeTitle).pointSize, weight: .bold)
        label.text = title
        label.sizingRule = .typographic
        let line = label.intrinsicContentSize.height
        label.sizingRule = .oversize
        return label.intrinsicContentSize.height > line
    }

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        private static var tallTitleSeen = false
        /// The bar as the person left the page; nil on a page that just opened.
        private var heightBefore: CGFloat?
        /// This page's title is the one that made iOS change the line.
        private var isFirstTallTitle = false

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            if !Self.tallTitleSeen, let title = page?.navigationItem.title, LargeTitleKeeper.isTall(title) {
                Self.tallTitleSeen = true
                isFirstTallTitle = true
            }
            transitionCoordinator?.animate(alongsideTransition: { [weak self] _ in self?.restore() })
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            restore()
            isFirstTallTitle = false
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            heightBefore = navigationController?.navigationBar.frame.height
        }

        /// The page this belongs to, while it is the one on screen.
        private var page: UIViewController? {
            guard let top = navigationController?.topViewController else { return nil }
            var controller: UIViewController? = self
            while let current = controller, current !== top { controller = current.parent }
            return controller
        }

        private func restore() {
            guard Self.tallTitleSeen, let page, let navigation = navigationController,
                  page.navigationItem.largeTitleDisplayMode != .never,
                  let scroll = page.contentScrollView(for: .top),
                  abs(scroll.contentOffset.y + scroll.adjustedContentInset.top) < 1 else { return }
            let bar = navigation.navigationBar
            // Beside a sidebar a page opens with the small title in every language.
            guard heightBefore.map({ bar.frame.height < $0 - 20 }) ?? (isFirstTallTitle && splitViewController?.isCollapsed != false) else { return }
            // Pulled down and let go: only that makes iOS measure the title again.
            scroll.contentOffset.y -= 200
            navigation.view.layoutIfNeeded()
            scroll.contentOffset.y = -scroll.adjustedContentInset.top
            navigation.view.layoutIfNeeded()
        }
    }
}

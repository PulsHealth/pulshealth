import UIKit

/// Saved exports in the menu of the app's icon on the Home Screen.
@MainActor
enum SavedExportShortcuts {
    /// iOS shows no more than four, one of them often its own.
    static let limit = 3
    private static let idKey = "savedExport"
    /// Set when the app starts, before any scene connects.
    static var open: ((SavedExport.ID) -> Void)?

    static func show(_ saved: [SavedExport]) {
        UIApplication.shared.shortcutItems = saved.prefix(limit).map { export in
            UIApplicationShortcutItem(
                type: "export", localizedTitle: export.name, localizedSubtitle: export.draft.rangeLabel(),
                icon: UIApplicationShortcutIcon(systemImageName: "square.and.arrow.up"),
                userInfo: [idKey: export.id.uuidString as NSString])
        }
    }

    static func handle(_ item: UIApplicationShortcutItem) -> Bool {
        guard let id = (item.userInfo?[idKey] as? String).flatMap(UUID.init(uuidString:)), let open else { return false }
        open(id)
        return true
    }
}

/// SwiftUI has nothing for a tap in the icon's menu: the scene's delegate hears
/// of it, on its options when it starts the app.
final class ShortcutDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let item = options.shortcutItem { _ = SavedExportShortcuts.handle(item) }
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = ShortcutSceneDelegate.self
        return configuration
    }
}

final class ShortcutSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(
        _ windowScene: UIWindowScene, performActionFor item: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(SavedExportShortcuts.handle(item))
    }
}

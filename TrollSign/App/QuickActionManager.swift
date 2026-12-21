import Foundation
import UIKit

enum QuickActionType: String {
    case signIPA = "com.trollsign.shortcut.signIPA"
    case installFromURL = "com.trollsign.shortcut.installURL"
}

@MainActor
final class QuickActionManager: ObservableObject {
    static let shared = QuickActionManager()
    @Published var pendingAction: QuickActionType?
}

final class TrollSignAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        if let shortcut = options.shortcutItem,
           let action = QuickActionType(rawValue: shortcut.type) {
            Task { @MainActor in
                QuickActionManager.shared.pendingAction = action
            }
        }
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = TrollSignSceneDelegate.self
        return config
    }
}

final class TrollSignSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(
        _ windowScene: UIWindowScene,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        if let action = QuickActionType(rawValue: shortcutItem.type) {
            Task { @MainActor in
                QuickActionManager.shared.pendingAction = action
            }
            completionHandler(true)
        } else {
            completionHandler(false)
        }
    }
}

import UIKit

struct ActionSheetOption {
    let title: String
    let style: UIAlertAction.Style
    let handler: () -> Void

    init(title: String, style: UIAlertAction.Style = .default, handler: @escaping () -> Void) {
        self.title = title
        self.style = style
        self.handler = handler
    }
}

@MainActor
enum NativeActionSheet {
    /// Presents a native bottom UIKit Action Sheet matching TrollStore on all iOS versions
    /// (avoiding iOS 26 SwiftUI `.confirmationDialog` mid-screen floating popover behavior).
    static func present(
        title: String? = nil,
        message: String? = nil,
        actions: [ActionSheetOption]
    ) {
        guard let rootVC = topMostViewController() else { return }

        let alert = UIAlertController(title: title, message: message, preferredStyle: .actionSheet)
        for item in actions {
            alert.addAction(UIAlertAction(title: item.title, style: item.style) { _ in
                item.handler()
            })
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))

        if let popover = alert.popoverPresentationController {
            popover.sourceView = rootVC.view
            popover.sourceRect = CGRect(
                x: rootVC.view.bounds.midX,
                y: rootVC.view.bounds.maxY - 60,
                width: 1,
                height: 1
            )
            popover.permittedArrowDirections = []
        }

        rootVC.present(alert, animated: true)
    }

    static func topMostViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

import Foundation
import UIKit
import ObjectiveC

enum AppLauncher {
    /// Attempts to open an installed iOS app using `LSApplicationWorkspace` first (works when privileged),
    /// then falls back to the app's registered `CFBundleURLSchemes` extracted from its `Info.plist`.
    @MainActor
    static func openApp(_ app: ImportedApp) async -> Bool {
        if openViaWorkspace(bundleID: app.bundleID) {
            return true
        }

        for scheme in app.urlSchemes {
            guard let url = URL(string: "\(scheme)://") else { continue }
            let opened = await withCheckedContinuation { continuation in
                UIApplication.shared.open(url, options: [:]) { success in
                    continuation.resume(returning: success)
                }
            }
            if opened {
                return true
            }
        }

        return false
    }

    /// Attempts to uninstall an app from iOS via `LSApplicationWorkspace` (succeeds when elevated/TrollStore;
    /// returns `false` cleanly on standard sandboxed installs).
    @discardableResult
    static func uninstallSystemApp(bundleID: String) -> Bool {
        guard let workspace = defaultWorkspace() else { return false }
        let selector = NSSelectorFromString("uninstallApplication:withOptions:")
        guard workspace.responds(to: selector),
              let method = class_getInstanceMethod(type(of: workspace), selector) else {
            return false
        }
        let imp = method_getImplementation(method)
        typealias UninstallFn = @convention(c) (AnyObject, Selector, NSString, NSDictionary?) -> ObjCBool
        let fn = unsafeBitCast(imp, to: UninstallFn.self)
        return fn(workspace, selector, bundleID as NSString, nil).boolValue
    }

    private static func openViaWorkspace(bundleID: String) -> Bool {
        guard let workspace = defaultWorkspace() else { return false }
        let selector = NSSelectorFromString("openApplicationWithBundleID:")
        guard workspace.responds(to: selector),
              let method = class_getInstanceMethod(type(of: workspace), selector) else {
            return false
        }
        let imp = method_getImplementation(method)
        typealias OpenFn = @convention(c) (AnyObject, Selector, NSString) -> ObjCBool
        let fn = unsafeBitCast(imp, to: OpenFn.self)
        return fn(workspace, selector, bundleID as NSString).boolValue
    }

    private static func defaultWorkspace() -> AnyObject? {
        guard let cls: AnyClass = NSClassFromString("LSApplicationWorkspace") else {
            return nil
        }
        let selector = NSSelectorFromString("defaultWorkspace")
        guard let method = class_getClassMethod(cls, selector) else {
            return nil
        }
        let imp = method_getImplementation(method)
        typealias DefaultWorkspaceFn = @convention(c) (AnyClass, Selector) -> AnyObject?
        let fn = unsafeBitCast(imp, to: DefaultWorkspaceFn.self)
        return fn(cls, selector)
    }
}

import SwiftUI

@main
struct TrollSignApp: App {
    @UIApplicationDelegateAdaptor(TrollSignAppDelegate.self) private var appDelegate

    @StateObject private var libraryStore: AppLibraryStore
    @StateObject private var certificateManager: CertificateManager
    @StateObject private var settings: SigningSettings
    @StateObject private var installer: AppInstaller
    @StateObject private var coordinator: ImportCoordinator

    init() {
        let library = AppLibraryStore()
        let certManager = CertificateManager()
        let settings = SigningSettings()
        let installer = AppInstaller()
        let coordinator = ImportCoordinator(
            libraryStore: library,
            certificateManager: certManager,
            settings: settings,
            installer: installer
        )

        _libraryStore = StateObject(wrappedValue: library)
        _certificateManager = StateObject(wrappedValue: certManager)
        _settings = StateObject(wrappedValue: settings)
        _installer = StateObject(wrappedValue: installer)
        _coordinator = StateObject(wrappedValue: coordinator)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(libraryStore)
                .environmentObject(certificateManager)
                .environmentObject(settings)
                .environmentObject(installer)
                .environmentObject(coordinator)
                .onOpenURL { url in
                    coordinator.handleIncomingURL(url)
                }
        }
    }
}

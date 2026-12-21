import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var coordinator: ImportCoordinator
    @ObservedObject private var quickActions = QuickActionManager.shared

    var body: some View {
        ZStack {
            TabView(selection: $coordinator.selectedTab) {
                AppsListView()
                    .tabItem {
                        Label("Apps", systemImage: "square.stack.3d.up.fill")
                    }
                    .tag(RootTab.apps)

                SettingsView()
                    .tabItem {
                        Label("Settings", systemImage: "gear")
                    }
                    .tag(RootTab.settings)
            }

            if let pending = coordinator.pendingInstall {
                InstallConfirmationView(
                    item: pending,
                    onCancel: {
                        coordinator.cancelPendingInstall()
                    },
                    onInstall: { options in
                        coordinator.confirmPendingInstall(with: options)
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .zIndex(50)
            }

            if let hudMessage = coordinator.hudMessage {
                TrollHUDView(message: hudMessage)
                    .transition(.opacity)
                    .zIndex(100)
            }
        }
        .animation(.easeInOut(duration: 0.18), value: coordinator.hudMessage != nil)
        .animation(.easeInOut(duration: 0.18), value: coordinator.pendingInstall != nil)
        .onChange(of: quickActions.pendingAction) { action in
            if action != nil {
                coordinator.selectedTab = .apps
            }
        }
        .alert(item: $coordinator.activeAlert) { alert in
            switch alert {
            case .noCertificate:
                return Alert(
                    title: Text("No Certificate Configured"),
                    message: Text("Import a .p12 certificate and .mobileprovision profile in Settings before installing apps."),
                    primaryButton: .default(Text("Go to Settings")) {
                        coordinator.selectedTab = .settings
                    },
                    secondaryButton: .cancel()
                )
            case .error(let title, let message):
                return Alert(
                    title: Text(title),
                    message: Text(message),
                    dismissButton: .default(Text("OK"))
                )
            }
        }
    }
}

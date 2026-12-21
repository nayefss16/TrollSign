import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum AppListSheet: Identifiable {
    case ipaPicker
    case modify(ImportedApp)
    case details(ImportedApp)

    var id: String {
        switch self {
        case .ipaPicker: return "ipaPicker"
        case .modify(let app): return "modify-\(app.id.uuidString)"
        case .details(let app): return "details-\(app.id.uuidString)"
        }
    }
}

struct AppsListView: View {
    @EnvironmentObject private var libraryStore: AppLibraryStore
    @EnvironmentObject private var coordinator: ImportCoordinator
    @ObservedObject private var quickActions = QuickActionManager.shared

    @State private var searchText = ""
    @State private var activeSheet: AppListSheet?

    private var filteredApps: [ImportedApp] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return libraryStore.apps }
        return libraryStore.apps.filter {
            $0.displayName.localizedCaseInsensitiveContains(query) ||
            $0.bundleID.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationView {
            Group {
                if libraryStore.apps.isEmpty {
                    emptyStateView
                } else {
                    List {
                        ForEach(filteredApps) { app in
                            Button {
                                presentAppActionSheet(for: app)
                            } label: {
                                AppRowView(app: app)
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button("Delete", role: .destructive) {
                                    libraryStore.delete(app)
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .refreshable {
                        await libraryStore.rescan()
                    }
                }
            }
            .navigationTitle("Apps")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $searchText, prompt: "Search")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        presentAddActionSheet()
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(item: $activeSheet) { sheet in
                switch sheet {
                case .ipaPicker:
                    DocumentPicker(contentTypes: [.item]) { url in
                        activeSheet = nil
                        coordinator.handleIncomingURL(url)
                    } onCancel: {
                        activeSheet = nil
                    }
                    .ignoresSafeArea()
                case .modify(let app):
                    ModifyAppDetailsSheet(app: app) { options in
                        coordinator.installImportedApp(app, options: options)
                    }
                case .details(let app):
                    AppDetailsSheet(app: app)
                }
            }
            .onAppear {
                handlePendingQuickAction(quickActions.pendingAction)
            }
            .onChange(of: quickActions.pendingAction) { action in
                handlePendingQuickAction(action)
            }
        }
        .navigationViewStyle(.stack)
    }

    private var emptyStateView: some View {
        VStack(spacing: 6) {
            Text("No Apps Imported")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(.secondary)

            Text("Tap + or share an .ipa file to install")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func handlePendingQuickAction(_ action: QuickActionType?) {
        guard let action else { return }
        quickActions.pendingAction = nil
        coordinator.selectedTab = .apps

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            switch action {
            case .signIPA:
                activeSheet = .ipaPicker
            case .installFromURL:
                presentInstallFromURLAlert()
            }
        }
    }

    private func presentAddActionSheet() {
        NativeActionSheet.present(
            title: nil,
            message: nil,
            actions: [
                ActionSheetOption(title: "Install IPA File") {
                    activeSheet = .ipaPicker
                },
                ActionSheetOption(title: "Install from URL") {
                    presentInstallFromURLAlert()
                }
            ]
        )
    }

    private func presentAppActionSheet(for app: ImportedApp) {
        var actions: [ActionSheetOption] = []

        if app.isInstalled {
            actions.append(ActionSheetOption(title: "Open") {
                coordinator.openInstalledApp(app)
            })
            actions.append(ActionSheetOption(title: "Reinstall") {
                coordinator.installImportedApp(app)
            })
        } else {
            actions.append(ActionSheetOption(title: "Install") {
                coordinator.installImportedApp(app)
            })
        }

        actions.append(ActionSheetOption(title: "Modify Details") {
            activeSheet = .modify(app)
        })
        actions.append(ActionSheetOption(title: "Show Details") {
            activeSheet = .details(app)
        })
        actions.append(ActionSheetOption(title: "Delete", style: .destructive) {
            libraryStore.delete(app)
        })

        NativeActionSheet.present(
            title: app.displayName,
            message: app.bundleID,
            actions: actions
        )
    }

    /// Uses UIAlertController so the native text-field alert works identically on iOS 15.0+ and newer.
    private func presentInstallFromURLAlert() {
        guard let rootVC = NativeActionSheet.topMostViewController() else { return }

        let alert = UIAlertController(
            title: "Install from URL",
            message: "Enter the direct download URL to an .ipa file.",
            preferredStyle: .alert
        )
        alert.addTextField { textField in
            textField.placeholder = "https://example.com/app.ipa"
            textField.keyboardType = .URL
            textField.autocapitalizationType = .none
            textField.autocorrectionType = .no
            textField.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Install", style: .default) { _ in
            let urlText = alert.textFields?.first?.text ?? ""
            coordinator.downloadAndInstall(from: urlText)
        })

        rootVC.present(alert, animated: true)
    }
}

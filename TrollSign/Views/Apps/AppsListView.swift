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

    @State private var searchText = ""
    @State private var showAddOptionsDialog = false
    @State private var selectedAppForActionSheet: ImportedApp?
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
                                selectedAppForActionSheet = app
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
                        showAddOptionsDialog = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .background(addActionSheetHost)
            .background(appRowActionSheetHost)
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

    private var addActionSheetHost: some View {
        Color.clear
            .confirmationDialog(
                "Install IPA",
                isPresented: $showAddOptionsDialog,
                titleVisibility: .hidden
            ) {
                Button("Install IPA File") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        activeSheet = .ipaPicker
                    }
                }
                Button("Install from URL") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        presentInstallFromURLAlert()
                    }
                }
                Button("Cancel", role: .cancel) {}
            }
    }

    private var appRowActionSheetHost: some View {
        Color.clear
            .confirmationDialog(
                selectedAppForActionSheet?.displayName ?? "",
                isPresented: Binding(
                    get: { selectedAppForActionSheet != nil },
                    set: { if !$0 { selectedAppForActionSheet = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let app = selectedAppForActionSheet {
                    Button("Install") {
                        selectedAppForActionSheet = nil
                        coordinator.installImportedApp(app)
                    }
                    Button("Modify Details") {
                        selectedAppForActionSheet = nil
                        activeSheet = .modify(app)
                    }
                    Button("Show Details") {
                        selectedAppForActionSheet = nil
                        activeSheet = .details(app)
                    }
                    Button("Delete", role: .destructive) {
                        selectedAppForActionSheet = nil
                        libraryStore.delete(app)
                    }
                    Button("Cancel", role: .cancel) {
                        selectedAppForActionSheet = nil
                    }
                }
            } message: {
                if let app = selectedAppForActionSheet {
                    Text(app.bundleID)
                }
            }
    }

    /// Uses UIAlertController so the native text-field alert works identically on iOS 15.0+ and newer.
    private func presentInstallFromURLAlert() {
        guard let rootVC = topMostViewController() else { return }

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

    private func topMostViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        var top = keyWindow?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}

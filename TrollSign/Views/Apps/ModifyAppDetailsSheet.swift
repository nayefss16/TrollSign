import SwiftUI
import UniformTypeIdentifiers

struct ModifyAppDetailsSheet: View {
    let app: ImportedApp
    let onSignAndInstall: (SigningOptions) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var displayName: String
    @State private var bundleID: String
    @State private var version: String
    @State private var stagedDylibURL: URL?
    @State private var dylibFileName: String?
    @State private var showDylibImporter = false
    @State private var dylibErrorMessage: String?

    private static var dylibContentTypes: [UTType] {
        var types: [UTType] = [.data]
        if let dylibType = UTType(filenameExtension: "dylib") {
            types.insert(dylibType, at: 0)
        }
        return types
    }

    init(app: ImportedApp, onSignAndInstall: @escaping (SigningOptions) -> Void) {
        self.app = app
        self.onSignAndInstall = onSignAndInstall
        _displayName = State(initialValue: app.displayName)
        _bundleID = State(initialValue: app.bundleID)
        _version = State(initialValue: app.version)
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("APP METADATA")) {
                    HStack {
                        Text("Name")
                            .foregroundColor(.secondary)
                        TextField("Display Name", text: $displayName)
                            .multilineTextAlignment(.trailing)
                            .disableAutocorrection(true)
                    }

                    HStack {
                        Text("Bundle ID")
                            .foregroundColor(.secondary)
                        TextField("com.example.app", text: $bundleID)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .disableAutocorrection(true)
                    }

                    HStack {
                        Text("Version")
                            .foregroundColor(.secondary)
                        TextField("1.0", text: $version)
                            .multilineTextAlignment(.trailing)
                            .disableAutocorrection(true)
                    }
                }

                Section(
                    header: Text("DYLIB INJECTION"),
                    footer: Text("Optionally inject a .dylib tweak into the app executable during signing.")
                ) {
                    if let dylibFileName {
                        HStack {
                            Text("Selected Dylib")
                            Spacer()
                            Text(dylibFileName)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }

                        Button("Remove Dylib", role: .destructive) {
                            if let stagedDylibURL {
                                try? FileManager.default.removeItem(at: stagedDylibURL)
                            }
                            self.stagedDylibURL = nil
                            self.dylibFileName = nil
                        }
                    }

                    Button(dylibFileName == nil ? "Select .dylib File" : "Change .dylib File") {
                        showDylibImporter = true
                    }
                }
            }
            .navigationTitle("Modify Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Install") {
                        let options = SigningOptions(
                            displayName: displayName != app.displayName ? displayName : nil,
                            bundleID: bundleID != app.bundleID ? bundleID : nil,
                            version: version != app.version ? version : nil,
                            dylibURL: stagedDylibURL
                        )
                        dismiss()
                        onSignAndInstall(options)
                    }
                    .font(.system(size: 16, weight: .semibold))
                }
            }
            .fileImporter(
                isPresented: $showDylibImporter,
                allowedContentTypes: Self.dylibContentTypes,
                allowsMultipleSelection: false
            ) { result in
                handleDylibSelection(result)
            }
            .alert("Dylib Error", isPresented: Binding(
                get: { dylibErrorMessage != nil },
                set: { if !$0 { dylibErrorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(dylibErrorMessage ?? "")
            }
        }
        .navigationViewStyle(.stack)
    }

    private func handleDylibSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }

            AppDirectories.ensureDirectory(AppDirectories.dylibsDirectory)
            let dest = AppDirectories.dylibsDirectory.appendingPathComponent(url.lastPathComponent)
            do {
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.copyItem(at: url, to: dest)
                self.stagedDylibURL = dest
                self.dylibFileName = url.lastPathComponent
            } catch {
                self.dylibErrorMessage = "Failed to import dylib: \(error.localizedDescription)"
            }
        case .failure(let error):
            self.dylibErrorMessage = error.localizedDescription
        }
    }
}

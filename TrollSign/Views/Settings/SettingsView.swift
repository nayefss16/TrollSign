import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum SettingsImportTarget: String, Identifiable {
    case bundle
    case p12
    case mobileProvision
    case tlsPEM

    var id: String { rawValue }
}

private enum SettingsAlert: Identifiable {
    case info(title: String, message: String)

    var id: String {
        switch self {
        case .info(let title, let message):
            return "\(title)-\(message)"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var certificateManager: CertificateManager
    @EnvironmentObject private var settings: SigningSettings
    @EnvironmentObject private var libraryStore: AppLibraryStore
    @EnvironmentObject private var coordinator: ImportCoordinator

    @State private var activeImportPicker: SettingsImportTarget?
    @State private var activeAlert: SettingsAlert?
    @State private var tempCacheSizeText: String = "0.0 MB"
    @State private var portText: String = "8443"

    var body: some View {
        NavigationView {
            Form {
                // Section 1 — Certificate Info (no header, matching TrollStore)
                Section {
                    HStack {
                        Text("Status")
                        Spacer()
                        Text(certificateStatusText)
                            .foregroundColor(certificateStatusColor)
                            .font(.system(size: 15, weight: .medium))
                    }

                    HStack {
                        Text("Team Name")
                        Spacer()
                        Text(certificateManager.profileInfo?.teamName ?? "—")
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }

                    HStack {
                        Text("Expires")
                        Spacer()
                        Text(expirationText)
                            .foregroundColor(expirationColor)
                            .lineLimit(1)
                    }
                }

                // Section 2 — Certificate
                Section(
                    header: Text("CERTIFICATE"),
                    footer: Text("Sideload users who only have a .p12 file can use TrollSign's own embedded provisioning profile automatically, or extract one from any signed .ipa. Certificates stay offline on your device.")
                ) {
                    Button {
                        presentBundleImportActionSheet()
                    } label: {
                        HStack {
                            Text("Import Sideload Certificate (.zip / URL)")
                                .foregroundColor(.blue)
                                .font(.system(size: 16, weight: .medium))
                            Spacer()
                            Image(systemName: "arrow.down.doc")
                                .foregroundColor(.blue)
                                .font(.system(size: 15))
                        }
                    }

                    Button {
                        activeImportPicker = .p12
                    } label: {
                        HStack {
                            Text("Import .p12 File")
                                .foregroundColor(.blue)
                            Spacer()
                            if let name = certificateManager.p12FileName {
                                Text(name)
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    if certificateManager.hasEmbeddedAppProfile {
                        Button {
                            do {
                                let info = try certificateManager.importEmbeddedAppProfile()
                                activeAlert = .info(
                                    title: "Sideload Profile Loaded",
                                    message: "Loaded embedded profile from TrollSign.\n\nTeam: \(info.teamName)\nExpires: \(info.formattedExpirationDate)"
                                )
                            } catch {
                                activeAlert = .info(
                                    title: "Profile Error",
                                    message: error.localizedDescription
                                )
                            }
                        } label: {
                            HStack {
                                Text("Use App's Sideload Profile")
                                    .foregroundColor(.blue)
                                Spacer()
                                if certificateManager.provisionFileName == "App Embedded Profile" {
                                    Text("Active")
                                        .font(.system(size: 13))
                                        .foregroundColor(.green)
                                }
                            }
                        }
                    }

                    Button {
                        activeImportPicker = .mobileProvision
                    } label: {
                        HStack {
                            Text("Import .mobileprovision / .ipa")
                                .foregroundColor(.blue)
                            Spacer()
                            if let name = certificateManager.provisionFileName {
                                Text(name)
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    SecureField("Certificate Password", text: $certificateManager.password)
                        .textContentType(.password)
                        .disableAutocorrection(true)

                    if certificateManager.hasAnyCertificateImported {
                        Button("Remove Certificate", role: .destructive) {
                            presentRemoveCertificateActionSheet()
                        }
                    }
                }

                // Section 3 — Signing & Installation
                Section(
                    header: Text("INSTALLATION"),
                    footer: Text("Semi-Local serves the signed IPA from 127.0.0.1 while generating a trusted HTTPS manifest via api.palera.in — no .pem certificate required. Switch to HTTPS Loopback if using a trusted loopback .pem certificate.")
                ) {
                    Toggle("Show Install Confirmation", isOn: $settings.showInstallConfirmation)
                    Toggle("Force Re-sign", isOn: $settings.forceResign)
                    Toggle("Remove Provisioning Profile", isOn: $settings.removeProvisioningProfile)

                    Picker("Server Mode", selection: $settings.serverMode) {
                        ForEach(LocalServerMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }

                    HStack {
                        Text("Port")
                        Spacer()
                        TextField("8443", text: $portText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                            .onChange(of: portText) { newValue in
                                let digits = newValue.filter(\.isNumber)
                                if digits != newValue {
                                    portText = digits
                                }
                                if let parsed = Int(digits), parsed >= 1024, parsed <= 65535 {
                                    settings.serverPort = parsed
                                }
                            }
                    }

                    if settings.serverMode == .httpsLoopback {
                        HStack {
                            Text("Loopback Host")
                            Spacer()
                            TextField("app.localhost.direct", text: $settings.loopbackHost)
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)
                                .multilineTextAlignment(.trailing)
                                .foregroundColor(.secondary)
                        }

                        Button {
                            activeImportPicker = .tlsPEM
                        } label: {
                            HStack {
                                Text("Import Server .pem Certificate")
                                    .foregroundColor(.blue)
                                Spacer()
                                if certificateManager.hasCustomTLS {
                                    Text("Imported")
                                        .font(.system(size: 13))
                                        .foregroundColor(.green)
                                }
                            }
                        }

                        if certificateManager.hasCustomTLS {
                            Button("Remove Server .pem Certificate", role: .destructive) {
                                certificateManager.removeCustomTLS()
                            }
                        }
                    } else if settings.serverMode == .customManifestServer {
                        HStack {
                            Text("Manifest URL")
                            Spacer()
                            TextField("https://example.com/genPlist", text: $settings.customManifestBaseURL)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)
                                .multilineTextAlignment(.trailing)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                // Section 4 — Maintenance
                Section {
                    Button {
                        let cleared = libraryStore.clearTemporaryFiles()
                        refreshTempCacheSize()
                        activeAlert = .info(
                            title: "Temporary Files Cleared",
                            message: "Removed \(cleared) of temporary signing and staging files."
                        )
                    } label: {
                        HStack {
                            Text("Clear Temporary Files")
                                .foregroundColor(.blue)
                            Spacer()
                            Text(tempCacheSizeText)
                                .font(.system(size: 14))
                                .foregroundColor(.secondary)
                        }
                    }
                }

                // Footer Section — TrollStore-style version & developer credits
                Section {
                    EmptyView()
                } footer: {
                    VStack(spacing: 4) {
                        Text("TrollSign v1.0")
                            .font(.footnote.weight(.medium))
                        Text("Developed by nayefss16")
                        Link("github.com/nayefss16", destination: URL(string: "https://github.com/nayefss16/TrollSign")!)
                    }
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.large)
            .onAppear {
                portText = "\(settings.serverPort)"
                certificateManager.reloadState()
                refreshTempCacheSize()
            }
            .sheet(item: $activeImportPicker) { target in
                DocumentPicker(contentTypes: [.item]) { url in
                    activeImportPicker = nil
                    handleFileImport(url: url, target: target)
                } onCancel: {
                    activeImportPicker = nil
                }
                .ignoresSafeArea()
            }
            .alert(item: $activeAlert) { alert in
                switch alert {
                case .info(let title, let message):
                    return Alert(
                        title: Text(title),
                        message: Text(message),
                        dismissButton: .default(Text("OK"))
                    )
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func presentBundleImportActionSheet() {
        NativeActionSheet.present(
            title: "Import Sideload Certificate",
            message: "Supports .zip and .esigncert bundles containing .p12, .mobileprovision, and password.",
            actions: [
                ActionSheetOption(title: "Import Certificate .zip File") {
                    activeImportPicker = .bundle
                },
                ActionSheetOption(title: "Download Certificate from URL") {
                    presentCertBundleURLAlert()
                }
            ]
        )
    }

    private func presentRemoveCertificateActionSheet() {
        NativeActionSheet.present(
            title: "Remove Certificate?",
            message: "This will delete your imported .p12, .mobileprovision, and Keychain password from this device.",
            actions: [
                ActionSheetOption(title: "Remove Certificate", style: .destructive) {
                    certificateManager.removeCertificate()
                }
            ]
        )
    }

    private var certificateStatusText: String {
        guard certificateManager.isConfigured else {
            return "Not Configured"
        }
        if let profile = certificateManager.profileInfo, profile.isExpired {
            return "Expired"
        }
        return "Valid"
    }

    private var certificateStatusColor: Color {
        guard certificateManager.isConfigured else {
            return .red
        }
        if let profile = certificateManager.profileInfo, profile.isExpired {
            return .red
        }
        return .green
    }

    private var expirationText: String {
        guard let info = certificateManager.profileInfo else {
            return "—"
        }
        if info.isExpired {
            return "Expired (\(info.formattedExpirationDate))"
        }
        if info.isExpiringSoon {
            return "\(info.formattedExpirationDate) (\(max(0, info.daysRemaining))d left)"
        }
        return info.formattedExpirationDate
    }

    private var expirationColor: Color {
        guard let info = certificateManager.profileInfo else {
            return .secondary
        }
        if info.isExpired {
            return .red
        }
        if info.isExpiringSoon {
            return .orange
        }
        return .secondary
    }

    private func refreshTempCacheSize() {
        tempCacheSizeText = libraryStore.formattedTemporaryCacheSize()
    }

    private func handleFileImport(url: URL, target: SettingsImportTarget) {
        do {
            switch target {
            case .bundle:
                let result = try certificateManager.importCertificateBundle(from: url)
                let passNote = result.passwordVerified
                    ? "Password was detected and verified automatically."
                    : "Enter your certificate password in the field below."
                activeAlert = .info(
                    title: "Certificate Imported",
                    message: "Team: \(result.teamName)\nExpires: \(result.expirationDateFormatted)\n\n\(passNote)"
                )
            case .p12:
                try certificateManager.importP12(from: url)
            case .mobileProvision:
                try certificateManager.importMobileProvision(from: url)
            case .tlsPEM:
                try certificateManager.importCustomTLSPEM(from: url)
            }
        } catch {
            activeAlert = .info(
                title: "Import Failed",
                message: error.localizedDescription
            )
        }
    }

    private func presentCertBundleURLAlert() {
        guard let rootVC = NativeActionSheet.topMostViewController() else { return }

        let alert = UIAlertController(
            title: "Download Certificate",
            message: "Paste a direct link to your sideloading certificate .zip file.",
            preferredStyle: .alert
        )
        alert.addTextField { textField in
            textField.placeholder = "https://example.com/certificate.zip"
            textField.keyboardType = .URL
            textField.autocapitalizationType = .none
            textField.autocorrectionType = .no
            textField.clearButtonMode = .whileEditing
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Import", style: .default) { _ in
            let urlText = alert.textFields?.first?.text ?? ""
            downloadCertificateBundle(from: urlText)
        })

        rootVC.present(alert, animated: true)
    }

    private func downloadCertificateBundle(from urlString: String) {
        coordinator.hudMessage = "Importing Certificate..."
        Task {
            do {
                let result = try await certificateManager.downloadAndImportCertificateBundle(from: urlString)
                coordinator.hudMessage = nil
                let passNote = result.passwordVerified
                    ? "Password was detected and verified automatically."
                    : "Enter your certificate password in the field below."
                activeAlert = .info(
                    title: "Certificate Imported",
                    message: "Team: \(result.teamName)\nExpires: \(result.expirationDateFormatted)\n\n\(passNote)"
                )
            } catch {
                coordinator.hudMessage = nil
                activeAlert = .info(
                    title: "Import Failed",
                    message: error.localizedDescription
                )
            }
        }
    }
}

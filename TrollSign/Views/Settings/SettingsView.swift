import SwiftUI
import UniformTypeIdentifiers

private enum SettingsImportTarget: String, Identifiable {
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

    @State private var activeImportPicker: SettingsImportTarget?
    @State private var showRemoveCertificateDialog = false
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
                    footer: Text("Certificates are stored locally on your device and used offline by zsign.")
                ) {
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

                    Button {
                        activeImportPicker = .mobileProvision
                    } label: {
                        HStack {
                            Text("Import .mobileprovision File")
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
                            showRemoveCertificateDialog = true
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

                // Footer Section — TrollStore-style version caption
                Section {
                    EmptyView()
                } footer: {
                    VStack(spacing: 2) {
                        Text("TrollSign v1.0")
                        Text("Local IPA Signer powered by zsign")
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
            .background(removeCertificateDialogHost)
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

    private var removeCertificateDialogHost: some View {
        Color.clear
            .confirmationDialog(
                "Remove Certificate?",
                isPresented: $showRemoveCertificateDialog,
                titleVisibility: .visible
            ) {
                Button("Remove Certificate", role: .destructive) {
                    certificateManager.removeCertificate()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will delete your imported .p12, .mobileprovision, and Keychain password from this device.")
            }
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
}

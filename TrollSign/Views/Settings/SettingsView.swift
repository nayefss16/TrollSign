import SwiftUI
import UniformTypeIdentifiers

private enum SettingsImportTarget {
    case p12
    case mobileProvision
    case tlsPEM

    var allowedTypes: [UTType] {
        var types: [UTType] = []
        switch self {
        case .p12:
            if let p12 = UTType(filenameExtension: "p12") { types.append(p12) }
            if let pfx = UTType(filenameExtension: "pfx") { types.append(pfx) }
            types.append(.pkcs12)
            types.append(.data)
        case .mobileProvision:
            if let mp = UTType(filenameExtension: "mobileprovision") { types.append(mp) }
            types.append(.data)
        case .tlsPEM:
            if let pem = UTType(filenameExtension: "pem") { types.append(pem) }
            if let crt = UTType(filenameExtension: "crt") { types.append(crt) }
            if let key = UTType(filenameExtension: "key") { types.append(key) }
            types.append(.plainText)
            types.append(.data)
        }
        return types
    }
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

    @State private var importTarget: SettingsImportTarget = .p12
    @State private var showFileImporter = false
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
                        importTarget = .p12
                        showFileImporter = true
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
                        importTarget = .mobileProvision
                        showFileImporter = true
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
                    footer: Text("iOS requires HTTPS for itms-services installation. Use a loopback TLS certificate (e.g. localhost.direct / backloop.dev) or a custom manifest endpoint.")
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
                    } else {
                        HStack {
                            Text("Manifest URL")
                            Spacer()
                            TextField("https://example.com", text: $settings.customManifestBaseURL)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)
                                .multilineTextAlignment(.trailing)
                                .foregroundColor(.secondary)
                        }
                    }

                    Button {
                        importTarget = .tlsPEM
                        showFileImporter = true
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
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: importTarget.allowedTypes,
                allowsMultipleSelection: false
            ) { result in
                handleFileImport(result)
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

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                switch importTarget {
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
        case .failure(let error):
            activeAlert = .info(
                title: "Import Failed",
                message: error.localizedDescription
            )
        }
    }
}

import Foundation
import Combine

enum CertificateImportError: LocalizedError {
    case accessDenied
    case invalidFile(String)

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            return "Permission was denied while accessing the selected file."
        case .invalidFile(let msg):
            return msg
        }
    }
}

@MainActor
final class CertificateManager: ObservableObject {
    @Published private(set) var hasP12: Bool = false
    @Published private(set) var hasMobileProvision: Bool = false
    @Published private(set) var profileInfo: ProvisioningProfileInfo?
    @Published private(set) var p12FileName: String?
    @Published private(set) var provisionFileName: String?
    @Published private(set) var hasCustomTLS: Bool = false
    @Published var password: String = "" {
        didSet {
            if password != oldValue {
                KeychainHelper.savePassword(password)
            }
        }
    }

    var p12URL: URL {
        AppDirectories.certificatesDirectory.appendingPathComponent("cert.p12")
    }

    var mobileProvisionURL: URL {
        AppDirectories.certificatesDirectory.appendingPathComponent("embedded.mobileprovision")
    }

    var customTLSCertURL: URL {
        AppDirectories.tlsDirectory.appendingPathComponent("custom_cert.pem")
    }

    var customTLSKeyURL: URL {
        AppDirectories.tlsDirectory.appendingPathComponent("custom_key.pem")
    }

    var isConfigured: Bool {
        hasP12 && hasMobileProvision && profileInfo != nil
    }

    var isValid: Bool {
        guard isConfigured, let info = profileInfo else { return false }
        return !info.isExpired
    }

    var hasAnyCertificateImported: Bool {
        hasP12 || hasMobileProvision
    }

    init() {
        self.password = KeychainHelper.loadPassword()
        reloadState()
    }

    func reloadState() {
        let fm = FileManager.default
        hasP12 = fm.fileExists(atPath: p12URL.path)
        hasMobileProvision = fm.fileExists(atPath: mobileProvisionURL.path)
        hasCustomTLS = fm.fileExists(atPath: customTLSCertURL.path) && fm.fileExists(atPath: customTLSKeyURL.path)

        p12FileName = hasP12 ? (UserDefaults.standard.string(forKey: "cert.p12Name") ?? "cert.p12") : nil
        provisionFileName = hasMobileProvision ? (UserDefaults.standard.string(forKey: "cert.provName") ?? "embedded.mobileprovision") : nil

        if hasMobileProvision {
            profileInfo = try? ProvisioningParser.parse(url: mobileProvisionURL)
        } else {
            profileInfo = nil
        }
    }

    func importP12(from url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw CertificateImportError.invalidFile("Failed to read .p12 file: \(error.localizedDescription)")
        }

        guard !data.isEmpty else {
            throw CertificateImportError.invalidFile("The selected .p12 file is empty.")
        }

        AppDirectories.ensureDirectory(AppDirectories.certificatesDirectory)
        try data.write(to: p12URL, options: .atomic)
        UserDefaults.standard.set(url.lastPathComponent, forKey: "cert.p12Name")
        reloadState()
    }

    func importMobileProvision(from url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw CertificateImportError.invalidFile("Failed to read .mobileprovision file: \(error.localizedDescription)")
        }

        // Validate provisioning profile before saving
        let parsed = try ProvisioningParser.parse(data: data)

        AppDirectories.ensureDirectory(AppDirectories.certificatesDirectory)
        try data.write(to: mobileProvisionURL, options: .atomic)
        UserDefaults.standard.set(url.lastPathComponent, forKey: "cert.provName")
        self.profileInfo = parsed
        reloadState()
    }

    /// Imports a `.pem` file containing a certificate chain and private key (combined PEM),
    /// or updates either the certificate or key PEM separately.
    func importCustomTLSPEM(from url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        guard let content = try? String(contentsOf: url, encoding: .utf8) else {
            throw CertificateImportError.invalidFile("Could not read PEM file as UTF-8 text.")
        }

        let certs = extractPEMBlocks(from: content, header: "CERTIFICATE")
        let keys = extractPEMBlocks(from: content, header: "PRIVATE KEY")
            + extractPEMBlocks(from: content, header: "RSA PRIVATE KEY")
            + extractPEMBlocks(from: content, header: "EC PRIVATE KEY")

        guard !certs.isEmpty || !keys.isEmpty else {
            throw CertificateImportError.invalidFile("No PEM CERTIFICATE or PRIVATE KEY blocks were found in the selected file.")
        }

        AppDirectories.ensureDirectory(AppDirectories.tlsDirectory)
        if !certs.isEmpty {
            let joined = certs.joined(separator: "\n") + "\n"
            try joined.write(to: customTLSCertURL, atomically: true, encoding: .utf8)
        }
        if let firstKey = keys.first {
            try (firstKey + "\n").write(to: customTLSKeyURL, atomically: true, encoding: .utf8)
        }
        reloadState()
    }

    func removeCustomTLS() {
        try? FileManager.default.removeItem(at: customTLSCertURL)
        try? FileManager.default.removeItem(at: customTLSKeyURL)
        reloadState()
    }

    func removeCertificate() {
        let fm = FileManager.default
        try? fm.removeItem(at: p12URL)
        try? fm.removeItem(at: mobileProvisionURL)
        UserDefaults.standard.removeObject(forKey: "cert.p12Name")
        UserDefaults.standard.removeObject(forKey: "cert.provName")
        KeychainHelper.deletePassword()
        password = ""
        reloadState()
    }

    private func extractPEMBlocks(from pem: String, header: String) -> [String] {
        let begin = "-----BEGIN \(header)-----"
        let end = "-----END \(header)-----"
        var results: [String] = []
        var searchStart = pem.startIndex

        while let startRange = pem.range(of: begin, range: searchStart..<pem.endIndex),
              let endRange = pem.range(of: end, range: startRange.upperBound..<pem.endIndex) {
            let block = String(pem[startRange.lowerBound..<endRange.upperBound])
            results.append(block)
            searchStart = endRange.upperBound
        }
        return results
    }
}

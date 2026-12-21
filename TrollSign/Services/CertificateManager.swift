import Foundation
import Combine
import ZIPFoundation

struct CertificateBundleImportResult {
    let teamName: String
    let expirationDateFormatted: String
    let passwordVerified: Bool
}

enum CertificateImportError: LocalizedError {
    case accessDenied
    case invalidFile(String)
    case invalidURL

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            return "Permission was denied while accessing the selected file."
        case .invalidFile(let msg):
            return msg
        case .invalidURL:
            return "Please enter a valid http:// or https:// certificate bundle URL."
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

    /// Imports a sideloading certificate bundle (`.zip`, `.esigncert`, `.ksign`) containing a `.p12`,
    /// a `.mobileprovision`, and optionally a password file (`.txt` / `.json`).
    func importCertificateBundle(from url: URL) throws -> CertificateBundleImportResult {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let archive: Archive
        do {
            archive = try Archive(url: url, accessMode: .read)
        } catch {
            throw CertificateImportError.invalidFile("Could not open certificate archive: \(error.localizedDescription)")
        }

        var p12Data: Data?
        var p12Name: String?
        var provData: Data?
        var provName: String?
        var textContents: [String] = []
        var jsonPasswordCandidates: [String] = []

        for entry in archive where entry.type == .file {
            let path = entry.path
            let fileName = (path as NSString).lastPathComponent
            if path.contains("__MACOSX/") || fileName.hasPrefix("._") || fileName.hasPrefix(".") {
                continue
            }

            let ext = (fileName as NSString).pathExtension.lowercased()

            if (ext == "p12" || ext == "pfx"), p12Data == nil {
                var data = Data()
                _ = try archive.extract(entry) { data.append($0) }
                if !data.isEmpty {
                    p12Data = data
                    p12Name = fileName
                }
            } else if ext == "mobileprovision", provData == nil {
                var data = Data()
                _ = try archive.extract(entry) { data.append($0) }
                if !data.isEmpty {
                    provData = data
                    provName = fileName
                }
            } else if (ext == "txt" || ext == "text" || fileName.lowercased().contains("pass")), entry.uncompressedSize <= 65_536 {
                var data = Data()
                _ = try? archive.extract(entry) { data.append($0) }
                if let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .ascii) {
                    textContents.append(text)
                }
            } else if ext == "json", entry.uncompressedSize <= 65_536 {
                var data = Data()
                _ = try? archive.extract(entry) { data.append($0) }
                if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    for key in ["password", "pass", "p12Password", "p12_password", "pwd"] {
                        if let val = obj[key] as? String {
                            jsonPasswordCandidates.append(val)
                        }
                    }
                }
            }
        }

        guard let extractedP12 = p12Data, let extractedP12Name = p12Name else {
            throw CertificateImportError.invalidFile("No .p12 file was found inside the certificate archive.")
        }
        guard let extractedProv = provData, let extractedProvName = provName else {
            throw CertificateImportError.invalidFile("No .mobileprovision file was found inside the certificate archive.")
        }

        // Validate provisioning profile before writing
        let parsedProfile = try ProvisioningParser.parse(data: extractedProv)

        AppDirectories.ensureDirectory(AppDirectories.certificatesDirectory)
        try extractedP12.write(to: p12URL, options: .atomic)
        try extractedProv.write(to: mobileProvisionURL, options: .atomic)
        UserDefaults.standard.set(extractedP12Name, forKey: "cert.p12Name")
        UserDefaults.standard.set(extractedProvName, forKey: "cert.provName")

        // Collect and cryptographically verify password candidates using OpenSSL PKCS12_parse
        var candidates: [String] = []
        candidates.append(contentsOf: jsonPasswordCandidates)
        for text in textContents {
            candidates.append(contentsOf: extractPasswordCandidates(from: text))
        }
        candidates.append(contentsOf: [
            "",
            "1",
            "123456",
            "1234",
            "AppleP12.com",
            "applep12.com",
            "kravasign",
            "dxsign",
            "maplesign"
        ])

        var seen = Set<String>()
        var verifiedPassword: String?
        for candidate in candidates where seen.insert(candidate).inserted {
            if ZSignBridge.validateP12(atPath: p12URL.path, password: candidate, errorMessage: nil) {
                verifiedPassword = candidate
                break
            }
        }

        if let verifiedPassword {
            self.password = verifiedPassword
        }

        self.profileInfo = parsedProfile
        reloadState()

        return CertificateBundleImportResult(
            teamName: parsedProfile.teamName,
            expirationDateFormatted: parsedProfile.formattedExpirationDate,
            passwordVerified: verifiedPassword != nil
        )
    }

    func downloadAndImportCertificateBundle(from rawURLString: String) async throws -> CertificateBundleImportResult {
        let trimmed = rawURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw CertificateImportError.invalidURL
        }

        let (tempFileURL, response) = try await URLSession.shared.download(from: url)
        defer { try? FileManager.default.removeItem(at: tempFileURL) }

        if let httpResponse = response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            throw CertificateImportError.invalidFile("Server returned HTTP \(httpResponse.statusCode).")
        }

        return try importCertificateBundle(from: tempFileURL)
    }

    private func extractPasswordCandidates(from text: String) -> [String] {
        var results: [String] = []
        let trimmedWhole = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedWhole.isEmpty && !trimmedWhole.contains("\n") && trimmedWhole.count <= 128 {
            results.append(trimmedWhole)
        }

        let lines = text.components(separatedBy: .newlines)
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            // Check labeled formats such as "Password: 123456", "Pass = abc", "كلمة المرور: 123"
            for sep in [":", "="] {
                if let range = line.range(of: sep) {
                    let keyPart = line[..<range.lowerBound].lowercased()
                    let valPart = line[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                    if !valPart.isEmpty && (keyPart.contains("pass") || keyPart.contains("pwd") || keyPart.contains("pw") || keyPart.contains("كلمة") || keyPart.contains("الرمز")) {
                        results.append(valPart)
                    }
                }
            }

            if line.count <= 64 && !line.contains(" ") {
                results.append(line)
            }
        }
        return results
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

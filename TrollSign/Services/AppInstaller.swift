import Foundation
import UIKit

enum AppInstallerError: LocalizedError {
    case invalidManifestServerURL
    case tlsCertificateGenerationFailed(String)
    case failedToOpenITMSURL

    var errorDescription: String? {
        switch self {
        case .invalidManifestServerURL:
            return "Please configure a valid HTTPS Custom Manifest Server URL in Settings (e.g. https://example.com/manifest.plist)."
        case .tlsCertificateGenerationFailed(let detail):
            return "Could not prepare local TLS certificate: \(detail)"
        case .failedToOpenITMSURL:
            return "iOS could not open the itms-services:// installation prompt."
        }
    }
}

@MainActor
final class AppInstaller: ObservableObject {
    private let server = LocalHTTPSServer()
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var keepAliveTimer: Timer?

    func install(
        signedIPAURL: URL,
        displayName: String,
        bundleID: String,
        version: String,
        iconData: Data?,
        settings: SigningSettings,
        certificateManager: CertificateManager
    ) async throws {
        let manifestURLString: String

        switch settings.serverMode {
        case .httpsLoopback:
            let port = (settings.serverPort >= 1024 && settings.serverPort <= 65535) ? settings.serverPort : 8443
            let host = settings.loopbackHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "app.localhost.direct"
                : settings.loopbackHost.trimmingCharacters(in: .whitespacesAndNewlines)

            let (certURL, keyURL) = try resolveTLSCertificatePair(
                host: host,
                certificateManager: certificateManager
            )

            let baseURL = "https://\(host):\(port)"
            let ipaEndpoint = "\(baseURL)/app.ipa"
            let iconEndpoint = iconData != nil ? "\(baseURL)/icon.png" : nil
            let manifestData = buildManifestPlist(
                ipaURLString: ipaEndpoint,
                iconURLString: iconEndpoint,
                bundleID: bundleID,
                version: version,
                title: displayName
            )

            let payload = HostedInstallPayload(
                manifestData: manifestData,
                ipaURL: signedIPAURL,
                iconData: iconData
            )

            try server.start(port: port, certURL: certURL, keyURL: keyURL, payload: payload)
            beginBackgroundKeepAlive()
            manifestURLString = "\(baseURL)/manifest.plist"

        case .customManifestServer:
            let raw = settings.customManifestBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard raw.lowercased().hasPrefix("https://"), URL(string: raw) != nil else {
                throw AppInstallerError.invalidManifestServerURL
            }

            // If user provided a base URL, also start local HTTPS server on loopback if needed, or construct manifest URL
            if raw.lowercased().hasSuffix(".plist") {
                manifestURLString = raw
            } else {
                let trimmed = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
                let port = (settings.serverPort >= 1024 && settings.serverPort <= 65535) ? settings.serverPort : 8443
                let (certURL, keyURL) = try resolveTLSCertificatePair(
                    host: URL(string: raw)?.host ?? "localhost",
                    certificateManager: certificateManager
                )
                let ipaEndpoint = "\(trimmed)/app.ipa"
                let iconEndpoint = iconData != nil ? "\(trimmed)/icon.png" : nil
                let manifestData = buildManifestPlist(
                    ipaURLString: ipaEndpoint,
                    iconURLString: iconEndpoint,
                    bundleID: bundleID,
                    version: version,
                    title: displayName
                )
                try server.start(
                    port: port,
                    certURL: certURL,
                    keyURL: keyURL,
                    payload: HostedInstallPayload(manifestData: manifestData, ipaURL: signedIPAURL, iconData: iconData)
                )
                beginBackgroundKeepAlive()
                manifestURLString = "\(trimmed)/manifest.plist"
            }
        }

        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?"))
        guard let encodedManifest = manifestURLString.addingPercentEncoding(withAllowedCharacters: allowed),
              let itmsURL = URL(string: "itms-services://?action=download-manifest&url=\(encodedManifest)") else {
            throw AppInstallerError.failedToOpenITMSURL
        }

        let opened = await withCheckedContinuation { continuation in
            UIApplication.shared.open(itmsURL, options: [:]) { success in
                continuation.resume(returning: success)
            }
        }

        if !opened {
            throw AppInstallerError.failedToOpenITMSURL
        }
    }

    func stopServer() {
        keepAliveTimer?.invalidate()
        keepAliveTimer = nil
        server.stop()
        endBackgroundKeepAlive()
    }

    private func resolveTLSCertificatePair(host: String, certificateManager: CertificateManager) throws -> (URL, URL) {
        if certificateManager.hasCustomTLS {
            return (certificateManager.customTLSCertURL, certificateManager.customTLSKeyURL)
        }

        AppDirectories.ensureDirectory(AppDirectories.tlsDirectory)
        let generatedCertURL = AppDirectories.tlsDirectory.appendingPathComponent("generated_cert.pem")
        let generatedKeyURL = AppDirectories.tlsDirectory.appendingPathComponent("generated_key.pem")

        let fm = FileManager.default
        if fm.fileExists(atPath: generatedCertURL.path) && fm.fileExists(atPath: generatedKeyURL.path) {
            return (generatedCertURL, generatedKeyURL)
        }

        var errorMessage: NSString?
        let ok = ZSignBridge.generateSelfSignedCertificate(
            toCertPath: generatedCertURL.path,
            keyPath: generatedKeyURL.path,
            commonName: host,
            errorMessage: &errorMessage
        )
        guard ok else {
            throw AppInstallerError.tlsCertificateGenerationFailed((errorMessage as String?) ?? "OpenSSL error")
        }
        return (generatedCertURL, generatedKeyURL)
    }

    private func buildManifestPlist(
        ipaURLString: String,
        iconURLString: String?,
        bundleID: String,
        version: String,
        title: String
    ) -> Data {
        var assets: [[String: Any]] = [
            [
                "kind": "software-package",
                "url": ipaURLString
            ]
        ]

        if let iconURLString {
            assets.append([
                "kind": "display-image",
                "needs-shine": false,
                "url": iconURLString
            ])
            assets.append([
                "kind": "full-size-image",
                "needs-shine": false,
                "url": iconURLString
            ])
        }

        let manifest: [String: Any] = [
            "items": [
                [
                    "assets": assets,
                    "metadata": [
                        "bundle-identifier": bundleID,
                        "bundle-version": version,
                        "kind": "software",
                        "title": title
                    ]
                ]
            ]
        ]

        return (try? PropertyListSerialization.data(fromPropertyList: manifest, format: .xml, options: 0)) ?? Data()
    }

    private func beginBackgroundKeepAlive() {
        endBackgroundKeepAlive()

        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "TrollSignLocalHTTPSInstall") { [weak self] in
            self?.stopServer()
        }

        // Automatically stop server after 5 minutes if user completed installation
        keepAliveTimer?.invalidate()
        keepAliveTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.stopServer()
            }
        }
    }

    private func endBackgroundKeepAlive() {
        if backgroundTaskID != .invalid {
            UIApplication.shared.endBackgroundTask(backgroundTaskID)
            backgroundTaskID = .invalid
        }
    }
}

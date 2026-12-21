import Foundation
import UIKit

enum AppInstallerError: LocalizedError {
    case invalidManifestServerURL
    case missingTrustedLoopbackCert
    case tlsCertificateGenerationFailed(String)
    case failedToOpenITMSURL

    var errorDescription: String? {
        switch self {
        case .invalidManifestServerURL:
            return "Please configure a valid HTTPS Custom Manifest Server URL in Settings (e.g. https://example.com/manifest.plist)."
        case .missingTrustedLoopbackCert:
            return "HTTPS Loopback requires a trusted .pem certificate. Import one in Settings or switch Server Mode to Semi-Local."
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

    private static let strictURLQueryAllowed: CharacterSet = {
        CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
    }()

    func install(
        signedIPAURL: URL,
        displayName: String,
        bundleID: String,
        version: String,
        iconData: Data?,
        settings: SigningSettings,
        certificateManager: CertificateManager
    ) async throws {
        let preferredPort = (settings.serverPort >= 1024 && settings.serverPort <= 65535) ? settings.serverPort : 8443
        let token = UUID().uuidString.prefix(8)
        let ipaPath = "/app_\(token).ipa"

        let manifestURLString: String

        switch settings.serverMode {
        case .semiLocal:
            // Serve the signed IPA over local HTTP loopback (127.0.0.1) so the IPA never leaves the device,
            // while generating a trusted HTTPS manifest.plist via api.palera.in/genPlist.
            let placeholderManifest = buildManifestPlist(
                ipaURLString: "http://127.0.0.1:\(preferredPort)\(ipaPath)",
                iconURLString: nil,
                bundleID: bundleID,
                version: version,
                title: displayName
            )
            let payload = HostedInstallPayload(
                manifestData: placeholderManifest,
                ipaURL: signedIPAURL,
                iconData: iconData
            )
            let boundPort = try server.startHTTP(port: preferredPort, payload: payload)
            beginBackgroundKeepAlive()

            let localIPAURL = "http://127.0.0.1:\(boundPort)\(ipaPath)"
            manifestURLString = buildSemiLocalManifestURL(
                bundleID: bundleID,
                displayName: displayName,
                version: version,
                fetchURL: localIPAURL
            )

        case .httpsLoopback:
            let host = settings.loopbackHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "app.localhost.direct"
                : settings.loopbackHost.trimmingCharacters(in: .whitespacesAndNewlines)

            let (certURL, keyURL) = try resolveTLSCertificatePair(
                host: host,
                certificateManager: certificateManager
            )

            let initialPayload = HostedInstallPayload(
                manifestData: Data(),
                ipaURL: signedIPAURL,
                iconData: iconData
            )
            let boundPort = try server.start(port: preferredPort, certURL: certURL, keyURL: keyURL, payload: initialPayload)

            let baseURL = "https://\(host):\(boundPort)"
            let ipaEndpoint = "\(baseURL)\(ipaPath)"
            let iconEndpoint = iconData != nil ? "\(baseURL)/icon.png" : nil
            let manifestData = buildManifestPlist(
                ipaURLString: ipaEndpoint,
                iconURLString: iconEndpoint,
                bundleID: bundleID,
                version: version,
                title: displayName
            )
            server.updatePayload(HostedInstallPayload(
                manifestData: manifestData,
                ipaURL: signedIPAURL,
                iconData: iconData
            ))
            beginBackgroundKeepAlive()
            manifestURLString = "\(baseURL)/manifest.plist"

        case .customManifestServer:
            let raw = settings.customManifestBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard raw.lowercased().hasPrefix("https://"), URL(string: raw) != nil else {
                throw AppInstallerError.invalidManifestServerURL
            }

            if raw.lowercased().contains("genplist") {
                let boundPort = try server.startHTTP(
                    port: preferredPort,
                    payload: HostedInstallPayload(manifestData: Data(), ipaURL: signedIPAURL, iconData: iconData)
                )
                beginBackgroundKeepAlive()
                let localIPAURL = "http://127.0.0.1:\(boundPort)\(ipaPath)"
                manifestURLString = buildSemiLocalManifestURL(
                    endpoint: raw,
                    bundleID: bundleID,
                    displayName: displayName,
                    version: version,
                    fetchURL: localIPAURL
                )
            } else if raw.lowercased().hasSuffix(".plist") {
                manifestURLString = raw
            } else {
                let trimmed = raw.hasSuffix("/") ? String(raw.dropLast()) : raw
                let (certURL, keyURL) = try resolveTLSCertificatePair(
                    host: URL(string: raw)?.host ?? "localhost",
                    certificateManager: certificateManager
                )
                let ipaEndpoint = "\(trimmed)\(ipaPath)"
                let iconEndpoint = iconData != nil ? "\(trimmed)/icon.png" : nil
                let manifestData = buildManifestPlist(
                    ipaURLString: ipaEndpoint,
                    iconURLString: iconEndpoint,
                    bundleID: bundleID,
                    version: version,
                    title: displayName
                )
                try server.start(
                    port: preferredPort,
                    certURL: certURL,
                    keyURL: keyURL,
                    payload: HostedInstallPayload(manifestData: manifestData, ipaURL: signedIPAURL, iconData: iconData)
                )
                beginBackgroundKeepAlive()
                manifestURLString = "\(trimmed)/manifest.plist"
            }
        }

        guard let encodedManifest = manifestURLString.addingPercentEncoding(withAllowedCharacters: Self.strictURLQueryAllowed),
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

    private func buildSemiLocalManifestURL(
        endpoint: String = "https://api.palera.in/genPlist",
        bundleID: String,
        displayName: String,
        version: String,
        fetchURL: String
    ) -> String {
        let encBundle = bundleID.addingPercentEncoding(withAllowedCharacters: Self.strictURLQueryAllowed) ?? bundleID
        let encName = displayName.addingPercentEncoding(withAllowedCharacters: Self.strictURLQueryAllowed) ?? displayName
        let encVersion = version.addingPercentEncoding(withAllowedCharacters: Self.strictURLQueryAllowed) ?? version
        let encFetch = fetchURL.addingPercentEncoding(withAllowedCharacters: Self.strictURLQueryAllowed) ?? fetchURL
        let base = endpoint.hasSuffix("?") ? String(endpoint.dropLast()) : endpoint
        return "\(base)?bundleid=\(encBundle)&name=\(encName)&version=\(encVersion)&fetchurl=\(encFetch)"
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
        let ok = SigningBridge.generateSelfSignedCertificate(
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

        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "TrollSignLocalInstallServer") { [weak self] in
            self?.stopServer()
        }

        // Automatically stop server after 10 minutes
        keepAliveTimer?.invalidate()
        keepAliveTimer = Timer.scheduledTimer(withTimeInterval: 600, repeats: false) { [weak self] _ in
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

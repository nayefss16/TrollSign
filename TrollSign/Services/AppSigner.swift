import Foundation

enum AppSignerError: LocalizedError {
    case missingCertificate
    case expiredCertificate
    case signingFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingCertificate:
            return "No signing certificate (.p12) and provisioning profile (.mobileprovision) are configured."
        case .expiredCertificate:
            return "The configured provisioning profile has expired. Please import a valid certificate in Settings."
        case .signingFailed(let message):
            return message
        }
    }
}

enum AppSigner {
    static func signIPA(
        inputURL: URL,
        p12URL: URL,
        mobileProvisionURL: URL,
        password: String,
        options: SigningOptions,
        forceResign: Bool,
        removeProvision: Bool
    ) async throws -> URL {
        AppDirectories.ensureDirectory(AppDirectories.signedStagingDirectory)
        let outputURL = AppDirectories.signedStagingDirectory
            .appendingPathComponent("signed_\(UUID().uuidString).ipa")

        return try await withCheckedThrowingContinuation { continuation in
            ZSignBridge.sign(
                withInputPath: inputURL.path,
                outputPath: outputURL.path,
                p12Path: p12URL.path,
                mobileProvisionPath: mobileProvisionURL.path,
                password: password,
                bundleID: options.normalizedBundleID,
                displayName: options.normalizedDisplayName,
                bundleVersion: options.normalizedVersion,
                dylibPath: options.dylibURL?.path,
                forceResign: forceResign,
                removeProvision: removeProvision
            ) { success, errorMessage in
                if success && FileManager.default.fileExists(atPath: outputURL.path) {
                    continuation.resume(returning: outputURL)
                } else {
                    try? FileManager.default.removeItem(at: outputURL)
                    let detail = errorMessage?.trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(throwing: AppSignerError.signingFailed(
                        (detail?.isEmpty == false) ? detail! : "zsign failed to sign the IPA."
                    ))
                }
            }
        }
    }
}

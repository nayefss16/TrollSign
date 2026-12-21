import Foundation
import SwiftUI
import UIKit

enum RootTab: Hashable {
    case apps
    case settings
}

struct PendingInstallItem: Identifiable, Equatable {
    let id = UUID()
    let stagedIPAURL: URL
    let metadata: ParsedIPAMetadata
    let existingAppID: UUID?
    let cleanupStagedFileAfterInstall: Bool
}

enum CoordinatorAlert: Identifiable {
    case noCertificate
    case error(title: String, message: String)

    var id: String {
        switch self {
        case .noCertificate:
            return "noCertificate"
        case .error(let title, let message):
            return "error-\(title)-\(message)"
        }
    }
}

@MainActor
final class ImportCoordinator: NSObject, ObservableObject {
    @Published var selectedTab: RootTab = .apps
    @Published var hudMessage: String?
    @Published var pendingInstall: PendingInstallItem?
    @Published var activeAlert: CoordinatorAlert?

    let libraryStore: AppLibraryStore
    let certificateManager: CertificateManager
    let settings: SigningSettings
    let installer: AppInstaller

    private var activeDownloadDelegate: IPADownloadDelegate?

    init(
        libraryStore: AppLibraryStore,
        certificateManager: CertificateManager,
        settings: SigningSettings,
        installer: AppInstaller
    ) {
        self.libraryStore = libraryStore
        self.certificateManager = certificateManager
        self.settings = settings
        self.installer = installer
        super.init()
    }

    // MARK: - Incoming File / Share Sheet / Cold & Warm Launch

    func handleIncomingURL(_ url: URL) {
        selectedTab = .apps

        Task {
            hudMessage = "Preparing..."

            let isSecurityScoped = url.startAccessingSecurityScopedResource()
            let isInboxFile = url.path.contains("/Documents/Inbox/")

            defer {
                if isSecurityScoped {
                    url.stopAccessingSecurityScopedResource()
                }
                if isInboxFile {
                    try? FileManager.default.removeItem(at: url)
                }
            }

            do {
                let stagedURL = try stageTemporaryCopy(of: url)
                let metadata = try await parseIPAOnBackground(url: stagedURL)

                hudMessage = nil
                presentOrStartInstall(
                    stagedIPAURL: stagedURL,
                    metadata: metadata,
                    existingAppID: nil,
                    cleanupStagedFile: true
                )
            } catch {
                hudMessage = nil
                activeAlert = .error(
                    title: "Import Failed",
                    message: error.localizedDescription
                )
            }
        }
    }

    // MARK: - Download from Direct URL

    func downloadAndInstall(from rawURLString: String) {
        let trimmed = rawURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            activeAlert = .error(
                title: "Invalid URL",
                message: "Please enter a valid http:// or https:// direct .ipa download link."
            )
            return
        }

        selectedTab = .apps
        hudMessage = "Downloading 0%..."

        Task {
            do {
                let downloadedURL = try await downloadIPAWithProgress(from: url)
                hudMessage = "Preparing..."
                let metadata = try await parseIPAOnBackground(url: downloadedURL)

                hudMessage = nil
                presentOrStartInstall(
                    stagedIPAURL: downloadedURL,
                    metadata: metadata,
                    existingAppID: nil,
                    cleanupStagedFile: true
                )
            } catch {
                hudMessage = nil
                activeAlert = .error(
                    title: "Download Failed",
                    message: error.localizedDescription
                )
            }
        }
    }

    // MARK: - Install Existing Imported App

    func installImportedApp(_ app: ImportedApp, options: SigningOptions = .default) {
        guard FileManager.default.fileExists(atPath: app.ipaURL.path) else {
            activeAlert = .error(
                title: "IPA Missing",
                message: "The stored .ipa file for \(app.displayName) could not be found."
            )
            return
        }

        Task {
            await performSigningAndInstall(
                sourceIPAURL: app.ipaURL,
                displayName: options.normalizedDisplayName ?? app.displayName,
                bundleID: options.normalizedBundleID ?? app.bundleID,
                version: options.normalizedVersion ?? app.version,
                iconData: app.iconURL.flatMap { try? Data(contentsOf: $0) },
                options: options,
                saveToLibraryMetadata: nil,
                updateExistingAppID: app.id,
                cleanupSourceURL: nil
            )
        }
    }

    // MARK: - Open Installed App

    func openInstalledApp(_ app: ImportedApp) {
        Task {
            let opened = await AppLauncher.openApp(app)
            if !opened {
                activeAlert = .error(
                    title: "Cannot Open \(app.displayName)",
                    message: "This app does not expose a URL scheme that sandboxed apps can launch. Open it directly from your Home Screen."
                )
            }
        }
    }

    // MARK: - Confirmation Dialog Actions

    func confirmPendingInstall(with options: SigningOptions) {
        guard let item = pendingInstall else { return }
        pendingInstall = nil

        let finalName = options.normalizedDisplayName ?? item.metadata.displayName
        let finalBundleID = options.normalizedBundleID ?? item.metadata.bundleID
        let finalVersion = options.normalizedVersion ?? item.metadata.version

        Task {
            await performSigningAndInstall(
                sourceIPAURL: item.stagedIPAURL,
                displayName: finalName,
                bundleID: finalBundleID,
                version: finalVersion,
                iconData: item.metadata.iconData,
                options: options,
                saveToLibraryMetadata: item.existingAppID == nil ? item.metadata : nil,
                updateExistingAppID: item.existingAppID,
                cleanupSourceURL: item.cleanupStagedFileAfterInstall ? item.stagedIPAURL : nil
            )
        }
    }

    func cancelPendingInstall() {
        if let item = pendingInstall, item.cleanupStagedFileAfterInstall {
            try? FileManager.default.removeItem(at: item.stagedIPAURL)
        }
        pendingInstall = nil
    }

    // MARK: - Private Flow Helpers

    private func presentOrStartInstall(
        stagedIPAURL: URL,
        metadata: ParsedIPAMetadata,
        existingAppID: UUID?,
        cleanupStagedFile: Bool
    ) {
        let item = PendingInstallItem(
            stagedIPAURL: stagedIPAURL,
            metadata: metadata,
            existingAppID: existingAppID,
            cleanupStagedFileAfterInstall: cleanupStagedFile
        )

        if settings.showInstallConfirmation {
            pendingInstall = item
        } else {
            Task {
                await performSigningAndInstall(
                    sourceIPAURL: item.stagedIPAURL,
                    displayName: metadata.displayName,
                    bundleID: metadata.bundleID,
                    version: metadata.version,
                    iconData: metadata.iconData,
                    options: .default,
                    saveToLibraryMetadata: existingAppID == nil ? metadata : nil,
                    updateExistingAppID: existingAppID,
                    cleanupSourceURL: cleanupStagedFile ? stagedIPAURL : nil
                )
            }
        }
    }

    private func performSigningAndInstall(
        sourceIPAURL: URL,
        displayName: String,
        bundleID: String,
        version: String,
        iconData: Data?,
        options: SigningOptions,
        saveToLibraryMetadata: ParsedIPAMetadata?,
        updateExistingAppID: UUID?,
        cleanupSourceURL: URL?
    ) async {
        // Persist imported app to library before signing so it is not lost if user needs to configure a certificate
        var storedIPAURL = sourceIPAURL
        var targetAppID = updateExistingAppID
        if let metadata = saveToLibraryMetadata {
            if let savedApp = try? libraryStore.saveImportedIPA(
                from: sourceIPAURL,
                metadata: metadata,
                overrides: options
            ) {
                storedIPAURL = savedApp.ipaURL
                targetAppID = savedApp.id
            }
        } else if let appID = updateExistingAppID {
            libraryStore.updateMetadata(
                for: appID,
                displayName: displayName,
                bundleID: bundleID,
                version: version
            )
        }

        defer {
            if let cleanupSourceURL {
                try? FileManager.default.removeItem(at: cleanupSourceURL)
            }
        }

        // Validate certificate configuration before running zsign
        guard certificateManager.isConfigured else {
            hudMessage = nil
            activeAlert = .noCertificate
            return
        }

        if let profile = certificateManager.profileInfo, profile.isExpired {
            hudMessage = nil
            activeAlert = .error(
                title: "Certificate Expired",
                message: "Your provisioning profile expired on \(profile.formattedExpirationDate). Import a valid certificate in Settings."
            )
            return
        }

        hudMessage = "Signing..."

        do {
            let signedIPAURL = try await AppSigner.signIPA(
                inputURL: storedIPAURL,
                p12URL: certificateManager.p12URL,
                mobileProvisionURL: certificateManager.mobileProvisionURL,
                password: certificateManager.password,
                options: options,
                forceResign: settings.forceResign,
                removeProvision: settings.removeProvisioningProfile
            )

            hudMessage = "Installing..."

            try await installer.install(
                signedIPAURL: signedIPAURL,
                displayName: displayName,
                bundleID: bundleID,
                version: version,
                iconData: iconData,
                settings: settings,
                certificateManager: certificateManager
            )

            if let targetAppID {
                libraryStore.markInstalled(
                    appID: targetAppID,
                    signedIPAFileName: signedIPAURL.lastPathComponent
                )
            }

            hudMessage = nil
        } catch {
            hudMessage = nil
            activeAlert = .error(
                title: "Installation Failed",
                message: error.localizedDescription
            )
        }
    }

    private func stageTemporaryCopy(of sourceURL: URL) throws -> URL {
        AppDirectories.ensureDirectory(AppDirectories.tempWorkingDirectory)
        let stagedURL = AppDirectories.tempWorkingDirectory
            .appendingPathComponent("import_\(UUID().uuidString).ipa")
        try? FileManager.default.removeItem(at: stagedURL)
        try FileManager.default.copyItem(at: sourceURL, to: stagedURL)
        return stagedURL
    }

    private func parseIPAOnBackground(url: URL) async throws -> ParsedIPAMetadata {
        try await Task.detached(priority: .userInitiated) {
            try IPAParser.parse(ipaURL: url)
        }.value
    }

    private func downloadIPAWithProgress(from url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let delegate = IPADownloadDelegate(
                onProgress: { [weak self] fraction in
                    Task { @MainActor in
                        let percent = max(0, min(100, Int(fraction * 100)))
                        self?.hudMessage = "Downloading \(percent)%..."
                    }
                },
                onComplete: { [weak self] result in
                    Task { @MainActor in
                        self?.activeDownloadDelegate = nil
                        continuation.resume(with: result)
                    }
                }
            )
            self.activeDownloadDelegate = delegate
            let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
            let task = session.downloadTask(with: url)
            task.resume()
        }
    }
}

private final class IPADownloadDelegate: NSObject, URLSessionDownloadDelegate {
    private let onProgress: (Double) -> Void
    private let onComplete: (Result<URL, Error>) -> Void
    private var finished = false

    init(
        onProgress: @escaping (Double) -> Void,
        onComplete: @escaping (Result<URL, Error>) -> Void
    ) {
        self.onProgress = onProgress
        self.onComplete = onComplete
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        if totalBytesExpectedToWrite > 0 {
            onProgress(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard !finished else { return }
        if let httpResponse = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            finished = true
            let err = NSError(
                domain: "TrollSignDownload",
                code: httpResponse.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "Server returned HTTP \(httpResponse.statusCode)."]
            )
            onComplete(.failure(err))
            session.finishTasksAndInvalidate()
            return
        }

        AppDirectories.ensureDirectory(AppDirectories.tempWorkingDirectory)
        let dest = AppDirectories.tempWorkingDirectory
            .appendingPathComponent("download_\(UUID().uuidString).ipa")
        do {
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: location, to: dest)
            finished = true
            onComplete(.success(dest))
        } catch {
            finished = true
            onComplete(.failure(error))
        }
        session.finishTasksAndInvalidate()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !finished else { return }
        if let error {
            finished = true
            onComplete(.failure(error))
            session.finishTasksAndInvalidate()
        }
    }
}

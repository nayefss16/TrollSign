import Foundation
import Combine

@MainActor
final class AppLibraryStore: ObservableObject {
    @Published private(set) var apps: [ImportedApp] = []

    private var metadataFileURL: URL {
        AppDirectories.applicationSupportDirectory.appendingPathComponent("library.json")
    }

    init() {
        migrateLegacyAppsIfNeeded()
        load()
    }

    private func migrateLegacyAppsIfNeeded() {
        let fm = FileManager.default
        let legacyDir = AppDirectories.legacyAppsDirectory
        guard fm.fileExists(atPath: legacyDir.path),
              let files = try? fm.contentsOfDirectory(at: legacyDir, includingPropertiesForKeys: nil) else {
            return
        }
        AppDirectories.ensureDirectory(AppDirectories.appsDirectory)
        for file in files where file.pathExtension.lowercased() == "ipa" {
            let dest = AppDirectories.appsDirectory.appendingPathComponent(file.lastPathComponent)
            if !fm.fileExists(atPath: dest.path) {
                try? fm.moveItem(at: file, to: dest)
            }
        }
    }

    func load() {
        let fm = FileManager.default
        if let data = try? Data(contentsOf: metadataFileURL),
           let decoded = try? JSONDecoder().decode([ImportedApp].self, from: data) {
            apps = decoded.filter { fm.fileExists(atPath: $0.ipaURL.path) }
            if apps.count != decoded.count {
                save()
            }
        } else {
            apps = []
        }
    }

    func rescan() async {
        let currentApps = self.apps
        let scanned: [ImportedApp] = await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            var updated: [ImportedApp] = []
            var trackedFileNames = Set<String>()

            // Verify existing entries and refresh file sizes / URL schemes if missing
            for var app in currentApps {
                guard fm.fileExists(atPath: app.ipaURL.path) else { continue }
                if let attrs = try? fm.attributesOfItem(atPath: app.ipaURL.path),
                   let size = (attrs[.size] as? NSNumber)?.int64Value {
                    app.fileSizeBytes = size
                }
                if app.urlSchemes.isEmpty, let parsed = try? IPAParser.parse(ipaURL: app.ipaURL) {
                    app.urlSchemes = parsed.urlSchemes
                }
                updated.append(app)
                trackedFileNames.insert(app.ipaFileName)
            }

            // Pick up any untracked .ipa files placed in Documents/Apps/ or Documents/
            let scanDirs = [AppDirectories.appsDirectory, AppDirectories.documentsDirectory]
            for dir in scanDirs {
                guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
                for file in files where file.pathExtension.lowercased() == "ipa" {
                    let isInAppsDir = (dir == AppDirectories.appsDirectory)
                    if isInAppsDir && trackedFileNames.contains(file.lastPathComponent) {
                        continue
                    }

                    guard let parsed = try? IPAParser.parse(ipaURL: file) else { continue }

                    let appID = UUID()
                    let targetName: String
                    if isInAppsDir {
                        targetName = file.lastPathComponent
                    } else {
                        targetName = "\(appID.uuidString).ipa"
                        let dest = AppDirectories.appsDirectory.appendingPathComponent(targetName)
                        try? fm.removeItem(at: dest)
                        do {
                            try fm.moveItem(at: file, to: dest)
                        } catch {
                            continue
                        }
                    }

                    var iconFileName: String?
                    if let iconData = parsed.iconData {
                        let name = "\(appID.uuidString).png"
                        let iconDest = AppDirectories.iconsDirectory.appendingPathComponent(name)
                        if (try? iconData.write(to: iconDest, options: .atomic)) != nil {
                            iconFileName = name
                        }
                    }

                    let imported = ImportedApp(
                        id: appID,
                        displayName: parsed.displayName,
                        bundleID: parsed.bundleID,
                        version: parsed.version,
                        buildVersion: parsed.buildVersion,
                        minimumOSVersion: parsed.minimumOSVersion,
                        ipaFileName: targetName,
                        signedIPAFileName: nil,
                        iconFileName: iconFileName,
                        fileSizeBytes: parsed.fileSizeBytes,
                        importedAt: Date(),
                        isInstalled: false,
                        urlSchemes: parsed.urlSchemes
                    )
                    updated.insert(imported, at: 0)
                    trackedFileNames.insert(targetName)
                }
            }

            updated.sort { $0.importedAt > $1.importedAt }
            return updated
        }.value

        self.apps = scanned
        save()
    }

    @discardableResult
    func saveImportedIPA(from sourceURL: URL, metadata: ParsedIPAMetadata, overrides: SigningOptions = .default) throws -> ImportedApp {
        let fm = FileManager.default
        let appID = UUID()
        let ipaFileName = "\(appID.uuidString).ipa"
        let ipaDest = AppDirectories.appsDirectory.appendingPathComponent(ipaFileName)

        AppDirectories.ensureDirectory(AppDirectories.appsDirectory)
        AppDirectories.ensureDirectory(AppDirectories.iconsDirectory)

        try? fm.removeItem(at: ipaDest)
        try fm.copyItem(at: sourceURL, to: ipaDest)

        var iconFileName: String?
        if let iconData = metadata.iconData {
            let name = "\(appID.uuidString).png"
            let iconDest = AppDirectories.iconsDirectory.appendingPathComponent(name)
            try? iconData.write(to: iconDest, options: .atomic)
            iconFileName = name
        }

        let finalName = overrides.normalizedDisplayName ?? metadata.displayName
        let finalBundleID = overrides.normalizedBundleID ?? metadata.bundleID
        let finalVersion = overrides.normalizedVersion ?? metadata.version

        let attrs = try? fm.attributesOfItem(atPath: ipaDest.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? metadata.fileSizeBytes

        let newApp = ImportedApp(
            id: appID,
            displayName: finalName,
            bundleID: finalBundleID,
            version: finalVersion,
            buildVersion: metadata.buildVersion,
            minimumOSVersion: metadata.minimumOSVersion,
            ipaFileName: ipaFileName,
            signedIPAFileName: nil,
            iconFileName: iconFileName,
            fileSizeBytes: size,
            importedAt: Date(),
            isInstalled: false,
            urlSchemes: metadata.urlSchemes
        )

        // Replace existing entry with same bundle ID if already imported so list stays tidy
        if let existingIndex = apps.firstIndex(where: { $0.bundleID == finalBundleID }) {
            let old = apps.remove(at: existingIndex)
            removeStoredFiles(for: old)
        }

        apps.insert(newApp, at: 0)
        save()
        return newApp
    }

    func updateMetadata(for appID: UUID, displayName: String, bundleID: String, version: String) {
        guard let idx = apps.firstIndex(where: { $0.id == appID }) else { return }
        apps[idx].displayName = displayName
        apps[idx].bundleID = bundleID
        apps[idx].version = version
        save()
    }

    func markInstalled(appID: UUID, signedIPAFileName: String?) {
        guard let idx = apps.firstIndex(where: { $0.id == appID }) else { return }
        if let oldSigned = apps[idx].signedIPAURL, oldSigned.lastPathComponent != signedIPAFileName {
            try? FileManager.default.removeItem(at: oldSigned)
        }
        apps[idx].isInstalled = true
        apps[idx].signedIPAFileName = signedIPAFileName
        save()
    }

    /// Completely deletes the app's local IPA, signed IPA copy, icon, metadata entry,
    /// and attempts system-level app removal when permitted by iOS.
    func delete(_ app: ImportedApp) {
        removeStoredFiles(for: app)
        apps.removeAll { $0.id == app.id }
        save()
        AppLauncher.uninstallSystemApp(bundleID: app.bundleID)
    }

    func delete(at offsets: IndexSet, from filteredApps: [ImportedApp]) {
        for index in offsets {
            guard filteredApps.indices.contains(index) else { continue }
            delete(filteredApps[index])
        }
    }

    private func removeStoredFiles(for app: ImportedApp) {
        let fm = FileManager.default
        try? fm.removeItem(at: app.ipaURL)
        if let signedURL = app.signedIPAURL {
            try? fm.removeItem(at: signedURL)
        }
        if let iconURL = app.iconURL {
            try? fm.removeItem(at: iconURL)
        }
    }

    func temporaryCacheSizeBytes() -> Int64 {
        let fm = FileManager.default
        let targets = [
            AppDirectories.tempWorkingDirectory,
            AppDirectories.documentsDirectory.appendingPathComponent("Inbox", isDirectory: true),
            fm.temporaryDirectory
        ]

        var countedPaths = Set<String>()
        var total: Int64 = 0

        for dir in targets {
            guard let enumerator = fm.enumerator(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }

            for case let fileURL as URL in enumerator {
                let standardized = fileURL.standardizedFileURL.path
                guard countedPaths.insert(standardized).inserted else { continue }
                if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                   values.isRegularFile == true,
                   let size = values.fileSize {
                    total += Int64(size)
                }
            }
        }
        return total
    }

    func formattedTemporaryCacheSize() -> String {
        let bytes = temporaryCacheSizeBytes()
        let mb = Double(bytes) / (1024.0 * 1024.0)
        return String(format: "%.1f MB", mb)
    }

    func clearTemporaryFiles() -> String {
        let freedFormatted = formattedTemporaryCacheSize()
        let fm = FileManager.default

        let inboxDir = AppDirectories.documentsDirectory.appendingPathComponent("Inbox", isDirectory: true)
        for dir in [AppDirectories.tempWorkingDirectory, inboxDir, fm.temporaryDirectory] {
            guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            for item in items {
                try? fm.removeItem(at: item)
            }
        }
        AppDirectories.ensureDirectory(AppDirectories.tempWorkingDirectory)
        return freedFormatted
    }

    private func save() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(apps)
            try data.write(to: metadataFileURL, options: .atomic)
        } catch {
            // Non-fatal persistence warning
        }
    }
}

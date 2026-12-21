import Foundation

struct ImportedApp: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var displayName: String
    var bundleID: String
    var version: String
    var buildVersion: String?
    var minimumOSVersion: String
    var ipaFileName: String
    var iconFileName: String?
    var fileSizeBytes: Int64
    var importedAt: Date

    var subtitle: String {
        "\(version) • \(bundleID)"
    }

    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    var ipaURL: URL {
        AppDirectories.appsDirectory.appendingPathComponent(ipaFileName)
    }

    var iconURL: URL? {
        guard let iconFileName else { return nil }
        return AppDirectories.iconsDirectory.appendingPathComponent(iconFileName)
    }
}

struct ParsedIPAMetadata: Equatable {
    let displayName: String
    let bundleID: String
    let version: String
    let buildVersion: String?
    let minimumOSVersion: String
    let fileSizeBytes: Int64
    let iconData: Data?
}

enum AppDirectories {
    static var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var applicationSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TrollSign", isDirectory: true)
        ensureDirectory(base)
        return base
    }

    static var appsDirectory: URL {
        let dir = applicationSupportDirectory.appendingPathComponent("Apps", isDirectory: true)
        ensureDirectory(dir)
        return dir
    }

    static var iconsDirectory: URL {
        let dir = applicationSupportDirectory.appendingPathComponent("Icons", isDirectory: true)
        ensureDirectory(dir)
        return dir
    }

    static var certificatesDirectory: URL {
        let dir = applicationSupportDirectory.appendingPathComponent("Certificates", isDirectory: true)
        ensureDirectory(dir)
        return dir
    }

    static var tlsDirectory: URL {
        let dir = applicationSupportDirectory.appendingPathComponent("TLS", isDirectory: true)
        ensureDirectory(dir)
        return dir
    }

    static var tempWorkingDirectory: URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("TrollSignTemp", isDirectory: true)
        ensureDirectory(dir)
        return dir
    }

    static var signedStagingDirectory: URL {
        let dir = tempWorkingDirectory.appendingPathComponent("Signed", isDirectory: true)
        ensureDirectory(dir)
        return dir
    }

    static var dylibsDirectory: URL {
        let dir = tempWorkingDirectory.appendingPathComponent("Dylibs", isDirectory: true)
        ensureDirectory(dir)
        return dir
    }

    static func ensureDirectory(_ url: URL) {
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }
}

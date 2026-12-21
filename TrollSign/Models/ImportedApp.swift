import Foundation

struct ImportedApp: Identifiable, Codable, Equatable, Hashable {
    let id: UUID
    var displayName: String
    var bundleID: String
    var version: String
    var buildVersion: String?
    var minimumOSVersion: String
    var ipaFileName: String
    var signedIPAFileName: String?
    var iconFileName: String?
    var fileSizeBytes: Int64
    var importedAt: Date
    var isInstalled: Bool
    var urlSchemes: [String]

    init(
        id: UUID,
        displayName: String,
        bundleID: String,
        version: String,
        buildVersion: String?,
        minimumOSVersion: String,
        ipaFileName: String,
        signedIPAFileName: String? = nil,
        iconFileName: String?,
        fileSizeBytes: Int64,
        importedAt: Date,
        isInstalled: Bool = false,
        urlSchemes: [String] = []
    ) {
        self.id = id
        self.displayName = displayName
        self.bundleID = bundleID
        self.version = version
        self.buildVersion = buildVersion
        self.minimumOSVersion = minimumOSVersion
        self.ipaFileName = ipaFileName
        self.signedIPAFileName = signedIPAFileName
        self.iconFileName = iconFileName
        self.fileSizeBytes = fileSizeBytes
        self.importedAt = importedAt
        self.isInstalled = isInstalled
        self.urlSchemes = urlSchemes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        displayName = try c.decode(String.self, forKey: .displayName)
        bundleID = try c.decode(String.self, forKey: .bundleID)
        version = try c.decode(String.self, forKey: .version)
        buildVersion = try c.decodeIfPresent(String.self, forKey: .buildVersion)
        minimumOSVersion = try c.decode(String.self, forKey: .minimumOSVersion)
        ipaFileName = try c.decode(String.self, forKey: .ipaFileName)
        signedIPAFileName = try c.decodeIfPresent(String.self, forKey: .signedIPAFileName)
        iconFileName = try c.decodeIfPresent(String.self, forKey: .iconFileName)
        fileSizeBytes = try c.decode(Int64.self, forKey: .fileSizeBytes)
        importedAt = try c.decode(Date.self, forKey: .importedAt)
        isInstalled = try c.decodeIfPresent(Bool.self, forKey: .isInstalled) ?? false
        urlSchemes = try c.decodeIfPresent([String].self, forKey: .urlSchemes) ?? []
    }

    var subtitle: String {
        "\(version) • \(bundleID)"
    }

    var formattedFileSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    var ipaURL: URL {
        AppDirectories.appsDirectory.appendingPathComponent(ipaFileName)
    }

    var signedIPAURL: URL? {
        guard let signedIPAFileName else { return nil }
        return AppDirectories.signedStagingDirectory.appendingPathComponent(signedIPAFileName)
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
    let urlSchemes: [String]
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

    static var legacyAppsDirectory: URL {
        applicationSupportDirectory.appendingPathComponent("Apps", isDirectory: true)
    }

    static var appsDirectory: URL {
        let dir = documentsDirectory.appendingPathComponent("Apps", isDirectory: true)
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

import Foundation

enum ProvisioningParserError: LocalizedError {
    case unreadableFile
    case missingPlistPayload
    case invalidPlistFormat

    var errorDescription: String? {
        switch self {
        case .unreadableFile:
            return "Could not read the .mobileprovision file."
        case .missingPlistPayload:
            return "No XML plist payload found inside the provisioning profile."
        case .invalidPlistFormat:
            return "The provisioning profile plist could not be decoded."
        }
    }
}

enum ProvisioningParser {
    static func parse(url: URL) throws -> ProvisioningProfileInfo {
        guard let rawData = try? Data(contentsOf: url) else {
            throw ProvisioningParserError.unreadableFile
        }
        return try parse(data: rawData)
    }

    static func parse(data: Data) throws -> ProvisioningProfileInfo {
        guard let startMarker = "<?xml".data(using: .utf8),
              let endMarker = "</plist>".data(using: .utf8),
              let startRange = data.range(of: startMarker),
              let endRange = data.range(of: endMarker, options: [], in: startRange.lowerBound..<data.endIndex) else {
            throw ProvisioningParserError.missingPlistPayload
        }

        let plistData = data.subdata(in: startRange.lowerBound..<endRange.upperBound)

        guard let plistObject = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil),
              let dict = plistObject as? [String: Any] else {
            throw ProvisioningParserError.invalidPlistFormat
        }

        let teamName = (dict["TeamName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown Team"
        let profileName = (dict["Name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Unknown Profile"
        let uuid = (dict["UUID"] as? String) ?? ""
        let expirationDate = (dict["ExpirationDate"] as? Date) ?? Date.distantPast
        let teamIdentifiers = dict["TeamIdentifier"] as? [String]
        let appIDName = dict["AppIDName"] as? String

        return ProvisioningProfileInfo(
            teamName: teamName,
            profileName: profileName,
            uuid: uuid,
            expirationDate: expirationDate,
            teamIdentifier: teamIdentifiers?.first,
            appIDName: appIDName
        )
    }
}

import Foundation
import UIKit
import ZIPFoundation

enum IPAParserError: LocalizedError {
    case invalidArchive(String)
    case missingInfoPlist
    case invalidInfoPlist

    var errorDescription: String? {
        switch self {
        case .invalidArchive(let detail):
            return "Unable to open IPA archive: \(detail)"
        case .missingInfoPlist:
            return "Could not locate Payload/*.app/Info.plist inside the IPA."
        case .invalidInfoPlist:
            return "The app's Info.plist could not be parsed."
        }
    }
}

enum IPAParser {
    static func parse(ipaURL: URL) throws -> ParsedIPAMetadata {
        let archive: Archive
        do {
            archive = try Archive(url: ipaURL, accessMode: .read)
        } catch {
            throw IPAParserError.invalidArchive(error.localizedDescription)
        }

        // Locate the top-level Payload/<AppName>.app/Info.plist entry (ignoring PlugIns / Watch nested apps)
        var infoPlistEntry: Entry?
        var appFolderPrefix: String?

        for entry in archive {
            let parts = entry.path.split(separator: "/").map(String.init)
            if parts.count == 3,
               parts[0] == "Payload",
               parts[1].lowercased().hasSuffix(".app"),
               parts[2] == "Info.plist" {
                infoPlistEntry = entry
                appFolderPrefix = "\(parts[0])/\(parts[1])/"
                break
            }
        }

        guard let plistEntry = infoPlistEntry, let appPrefix = appFolderPrefix else {
            throw IPAParserError.missingInfoPlist
        }

        var plistData = Data()
        _ = try archive.extract(plistEntry) { chunk in
            plistData.append(chunk)
        }

        guard let plistObject = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil),
              let info = plistObject as? [String: Any] else {
            throw IPAParserError.invalidInfoPlist
        }

        let displayName = (info["CFBundleDisplayName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? (info["CFBundleName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? (info["CFBundleExecutable"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? ipaURL.deletingPathExtension().lastPathComponent

        let bundleID = (info["CFBundleIdentifier"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? "unknown.bundle.id"

        let shortVersion = (info["CFBundleShortVersionString"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        let buildVersion = (info["CFBundleVersion"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        let version = shortVersion ?? buildVersion ?? "1.0"

        let minOS = (info["MinimumOSVersion"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            ?? "Unknown"

        let attrs = try? FileManager.default.attributesOfItem(atPath: ipaURL.path)
        let fileSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

        let iconData = extractBestIconData(from: archive, appPrefix: appPrefix, info: info)
        let urlSchemes = extractURLSchemes(from: info)

        return ParsedIPAMetadata(
            displayName: displayName,
            bundleID: bundleID,
            version: version,
            buildVersion: buildVersion,
            minimumOSVersion: minOS,
            fileSizeBytes: fileSize,
            iconData: iconData,
            urlSchemes: urlSchemes
        )
    }

    private static func extractURLSchemes(from info: [String: Any]) -> [String] {
        guard let urlTypes = info["CFBundleURLTypes"] as? [[String: Any]] else {
            return []
        }
        var schemes: [String] = []
        var seen = Set<String>()
        for entry in urlTypes {
            guard let list = entry["CFBundleURLSchemes"] as? [String] else { continue }
            for raw in list {
                let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleaned.isEmpty,
                      !cleaned.contains("$"),
                      !cleaned.hasPrefix("fbapi"),
                      !cleaned.hasPrefix("fbauth") else { continue }
                if seen.insert(cleaned.lowercased()).inserted {
                    schemes.append(cleaned)
                }
            }
        }
        return schemes
    }

    private static func extractBestIconData(from archive: Archive, appPrefix: String, info: [String: Any]) -> Data? {
        var iconBaseNames: [String] = []

        func collectIconNames(from dict: [String: Any]?) {
            guard let icons = dict,
                  let primary = icons["CFBundlePrimaryIcon"] as? [String: Any] else { return }
            if let files = primary["CFBundleIconFiles"] as? [String] {
                iconBaseNames.append(contentsOf: files)
            }
            if let iconName = primary["CFBundleIconName"] as? String {
                iconBaseNames.append(iconName)
            }
        }

        collectIconNames(from: info["CFBundleIcons"] as? [String: Any])
        collectIconNames(from: info["CFBundleIcons~ipad"] as? [String: Any])

        if let legacyFiles = info["CFBundleIconFiles"] as? [String] {
            iconBaseNames.append(contentsOf: legacyFiles)
        }
        if let legacyFile = info["CFBundleIconFile"] as? String {
            iconBaseNames.append(legacyFile)
        }

        let normalizedPrefixes = Set(iconBaseNames.map {
            ($0 as NSString).deletingPathExtension.lowercased()
        })

        // Gather all root-level PNG entries inside Payload/*.app/
        var candidates: [(entry: Entry, score: Int)] = []

        for entry in archive where entry.path.hasPrefix(appPrefix) {
            let relative = String(entry.path.dropFirst(appPrefix.count))
            guard !relative.contains("/"), relative.lowercased().hasSuffix(".png") else { continue }

            let lower = relative.lowercased()
            let base = (lower as NSString).deletingPathExtension

            var score = 0
            if normalizedPrefixes.contains(where: { base == $0 || base.hasPrefix($0) }) {
                score += 1000
            } else if lower.contains("appicon") || lower.hasPrefix("icon") {
                score += 400
            } else {
                continue
            }

            if lower.contains("@3x") { score += 300 }
            else if lower.contains("@2x") { score += 200 }

            if lower.contains("1024") { score += 180 }
            else if lower.contains("83.5") || lower.contains("76") { score += 140 }
            else if lower.contains("60") { score += 160 }
            else if lower.contains("120") || lower.contains("180") { score += 170 }

            // Favor larger uncompressed PNG payloads as a tie-breaker
            score += min(Int(entry.uncompressedSize / 1024), 100)
            candidates.append((entry, score))
        }

        candidates.sort { $0.score > $1.score }

        for candidate in candidates {
            var raw = Data()
            do {
                _ = try archive.extract(candidate.entry) { chunk in
                    raw.append(chunk)
                }
            } catch {
                continue
            }
            // UIImage natively decodes both standard PNG and Apple CgBI-crushed PNGs
            if let uiImage = UIImage(data: raw), let normalizedPNG = uiImage.pngData() {
                return normalizedPNG
            }
        }

        return nil
    }
}

private extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}

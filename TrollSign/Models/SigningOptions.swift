import Foundation

struct SigningOptions: Equatable {
    var displayName: String?
    var bundleID: String?
    var version: String?
    var dylibURL: URL?

    var normalizedDisplayName: String? {
        let trimmed = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    var normalizedBundleID: String? {
        let trimmed = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    var normalizedVersion: String? {
        let trimmed = version?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    static let `default` = SigningOptions()
}

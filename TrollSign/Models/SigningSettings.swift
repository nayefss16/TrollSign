import Foundation
import Combine

enum LocalServerMode: String, CaseIterable, Identifiable {
    case semiLocal = "Semi-Local"
    case httpsLoopback = "HTTPS Loopback"
    case customManifestServer = "Custom Manifest Server"

    var id: String { rawValue }
}

final class SigningSettings: ObservableObject {
    private enum Keys {
        static let showInstallConfirmation = "settings.showInstallConfirmation"
        static let forceResign = "settings.forceResign"
        static let removeProvisioningProfile = "settings.removeProvisioningProfile"
        static let serverMode = "settings.serverMode.v2"
        static let serverPort = "settings.serverPort"
        static let loopbackHost = "settings.loopbackHost"
        static let customManifestBaseURL = "settings.customManifestBaseURL"
    }

    @Published var showInstallConfirmation: Bool {
        didSet { UserDefaults.standard.set(showInstallConfirmation, forKey: Keys.showInstallConfirmation) }
    }

    @Published var forceResign: Bool {
        didSet { UserDefaults.standard.set(forceResign, forKey: Keys.forceResign) }
    }

    @Published var removeProvisioningProfile: Bool {
        didSet { UserDefaults.standard.set(removeProvisioningProfile, forKey: Keys.removeProvisioningProfile) }
    }

    @Published var serverMode: LocalServerMode {
        didSet { UserDefaults.standard.set(serverMode.rawValue, forKey: Keys.serverMode) }
    }

    @Published var serverPort: Int {
        didSet { UserDefaults.standard.set(serverPort, forKey: Keys.serverPort) }
    }

    @Published var loopbackHost: String {
        didSet { UserDefaults.standard.set(loopbackHost, forKey: Keys.loopbackHost) }
    }

    @Published var customManifestBaseURL: String {
        didSet { UserDefaults.standard.set(customManifestBaseURL, forKey: Keys.customManifestBaseURL) }
    }

    init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Keys.showInstallConfirmation) == nil {
            self.showInstallConfirmation = true
        } else {
            self.showInstallConfirmation = defaults.bool(forKey: Keys.showInstallConfirmation)
        }

        if defaults.object(forKey: Keys.forceResign) == nil {
            self.forceResign = true
        } else {
            self.forceResign = defaults.bool(forKey: Keys.forceResign)
        }

        self.removeProvisioningProfile = defaults.bool(forKey: Keys.removeProvisioningProfile)

        if let rawMode = defaults.string(forKey: Keys.serverMode),
           let parsedMode = LocalServerMode(rawValue: rawMode) {
            self.serverMode = parsedMode
        } else {
            self.serverMode = .semiLocal
        }

        let storedPort = defaults.integer(forKey: Keys.serverPort)
        self.serverPort = (storedPort >= 1024 && storedPort <= 65535) ? storedPort : 8443

        let storedHost = defaults.string(forKey: Keys.loopbackHost)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.loopbackHost = (storedHost?.isEmpty == false) ? storedHost! : "app.localhost.direct"

        self.customManifestBaseURL = defaults.string(forKey: Keys.customManifestBaseURL) ?? ""
    }
}

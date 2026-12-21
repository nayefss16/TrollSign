import Foundation

struct ProvisioningProfileInfo: Equatable {
    let teamName: String
    let profileName: String
    let uuid: String
    let expirationDate: Date
    let teamIdentifier: String?
    let appIDName: String?

    var isExpired: Bool {
        expirationDate <= Date()
    }

    var daysRemaining: Int {
        let calendar = Calendar.current
        let components = calendar.dateComponents([.day], from: Date(), to: expirationDate)
        return components.day ?? 0
    }

    var isExpiringSoon: Bool {
        !isExpired && daysRemaining < 7
    }

    var formattedExpirationDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: expirationDate)
    }
}

import SwiftUI

struct AppRowView: View {
    let app: ImportedApp

    var body: some View {
        HStack(spacing: 12) {
            AppIconView(iconURL: app.iconURL, size: 42, cornerRadius: 10)

            VStack(alignment: .leading, spacing: 2) {
                Text(app.displayName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)

                Text(app.subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

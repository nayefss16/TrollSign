import SwiftUI
import UIKit

struct AppIconView: View {
    let iconURL: URL?
    let iconData: Data?
    let size: CGFloat
    let cornerRadius: CGFloat

    init(iconURL: URL? = nil, iconData: Data? = nil, size: CGFloat = 42, cornerRadius: CGFloat = 10) {
        self.iconURL = iconURL
        self.iconData = iconData
        self.size = size
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        Group {
            if let uiImage = loadUIImage() {
                Image(uiImage: uiImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color(UIColor.secondarySystemFill)
                    Image(systemName: "app.fill")
                        .font(.system(size: size * 0.48, weight: .regular))
                        .foregroundColor(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5)
        )
    }

    private func loadUIImage() -> UIImage? {
        if let iconData, let img = UIImage(data: iconData) {
            return img
        }
        if let iconURL, let data = try? Data(contentsOf: iconURL), let img = UIImage(data: data) {
            return img
        }
        return nil
    }
}

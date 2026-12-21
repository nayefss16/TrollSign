import SwiftUI
import UIKit

struct AppDetailsSheet: View {
    let app: ImportedApp
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                Section {
                    HStack(spacing: 14) {
                        AppIconView(iconURL: app.iconURL, size: 54, cornerRadius: 12)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(app.displayName)
                                .font(.system(size: 17, weight: .semibold))
                            Text(app.bundleID)
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section(header: Text("INFO.PLIST METADATA")) {
                    detailRow("Name", value: app.displayName)
                    detailRow("Bundle ID", value: app.bundleID, copyable: true)
                    detailRow("Version", value: app.version)
                    if let buildVersion = app.buildVersion, buildVersion != app.version {
                        detailRow("Build", value: buildVersion)
                    }
                    detailRow("Minimum iOS Version", value: app.minimumOSVersion)
                    detailRow("File Size", value: app.formattedFileSize)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("App Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    @ViewBuilder
    private func detailRow(_ label: String, value: String, copyable: Bool = false) -> some View {
        HStack {
            Text(label)
                .foregroundColor(.primary)
            Spacer(minLength: 12)
            Text(value)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if copyable {
                UIPasteboard.general.string = value
            }
        }
    }
}

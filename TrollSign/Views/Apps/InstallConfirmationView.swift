import SwiftUI

struct InstallConfirmationView: View {
    let item: PendingInstallItem
    let onCancel: () -> Void
    let onInstall: (SigningOptions) -> Void

    @State private var showModifyFields = false
    @State private var editedName: String
    @State private var editedBundleID: String

    init(
        item: PendingInstallItem,
        onCancel: @escaping () -> Void,
        onInstall: @escaping (SigningOptions) -> Void
    ) {
        self.item = item
        self.onCancel = onCancel
        self.onInstall = onInstall
        _editedName = State(initialValue: item.metadata.displayName)
        _editedBundleID = State(initialValue: item.metadata.bundleID)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.36)
                .ignoresSafeArea()
                .onTapGesture {
                    // Keep dialog modal like native UIAlertController
                }

            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    AppIconView(iconData: item.metadata.iconData, size: 56, cornerRadius: 13)
                        .padding(.top, 2)

                    Text(item.metadata.displayName)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.primary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)

                    VStack(spacing: 3) {
                        Text("Version: \(item.metadata.version)")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)

                        Text("Bundle ID: \(item.metadata.bundleID)")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                    }

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showModifyFields.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("Modify before installing")
                                .font(.system(size: 13, weight: .medium))
                            Image(systemName: showModifyFields ? "chevron.up" : "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundColor(.accentColor)
                    }
                    .padding(.top, 4)

                    if showModifyFields {
                        VStack(spacing: 8) {
                            TextField("Display Name", text: $editedName)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 14))
                                .disableAutocorrection(true)

                            TextField("Bundle ID", text: $editedBundleID)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 14))
                                .textInputAutocapitalization(.never)
                                .disableAutocorrection(true)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 20)
                .padding(.bottom, 16)

                Divider()

                HStack(spacing: 0) {
                    Button(action: onCancel) {
                        Text("Cancel")
                            .font(.system(size: 17, weight: .regular))
                            .foregroundColor(.accentColor)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }

                    Divider()
                        .frame(height: 44)

                    Button {
                        let nameOverride = (showModifyFields && editedName != item.metadata.displayName) ? editedName : nil
                        let idOverride = (showModifyFields && editedBundleID != item.metadata.bundleID) ? editedBundleID : nil
                        let options = SigningOptions(
                            displayName: nameOverride,
                            bundleID: idOverride,
                            version: nil,
                            dylibURL: nil
                        )
                        onInstall(options)
                    } label: {
                        Text("Install")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.blue)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                }
            }
            .frame(width: 294)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
            )
            .shadow(color: Color.black.opacity(0.22), radius: 22, x: 0, y: 10)
        }
    }
}

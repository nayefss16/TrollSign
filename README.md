<div align="center">
  <img src="TrollSign/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" alt="TrollSign App Icon" width="128" height="128" style="border-radius: 28px;" />
  <h1>TrollSign</h1>
  <p>On-device iOS IPA signer built in SwiftUI (iOS 15.0+) with <code>zsign</code>, replicating TrollStore's minimal native iOS experience.</p>
  <p>
    <a href="https://github.com/nayefss16/TrollSign/releases/latest">
      <img src="https://img.shields.io/badge/Download-TrollSign.ipa-007AFF?style=for-the-badge&logo=apple&logoColor=white" alt="Download TrollSign.ipa" />
    </a>
  </p>
</div>

---

## Features
- **Exact TrollStore Aesthetic**: Two-tab native iOS layout (`Apps` and `Settings`), Light & Dark Mode support, pull-to-refresh, pull-down search, swipe-to-delete, and centered `.ultraThinMaterial` status HUD.
- **Share Sheet & Document Import**: Opens `.ipa` files directly from Files, Safari, Telegram, or via `+` (`Install IPA File` / `Install from URL`).
- **One-Tap Sideload Certificate Import**: Import `.zip` / `.esigncert` certificate bundles from Files or URL with automatic `.p12`, `.mobileprovision`, and password detection & OpenSSL verification.
- **On-Device Signing (`zsign`)**: Powered by C++17 `zsign` + OpenSSL 3.x with Bundle ID, Display Name, Version overrides, optional `.dylib` injection, Force Re-sign, and Provisioning Profile stripping.
- **Semi-Local & HTTPS Loopback Installer (`itms-services://`)**: Built-in `SwiftNIO` + `NIOSSL` local server with `GET`, `HEAD`, and byte-range streaming, Semi-Local zero-setup install mode, custom `.pem` TLS certificate import, and iOS background task keep-alive.
- **Keychain Security**: `.p12` certificate password is stored exclusively in iOS Keychain.
- **No Local Mac Required**: Uses `XcodeGen` (`project.yml`) and GitHub Actions (`macos-latest`) to automatically build and publish `TrollSign.ipa`.

## Download & Build
Download the latest prebuilt **`TrollSign.ipa`** directly from the [Releases](https://github.com/nayefss16/TrollSign/releases/latest) page, or trigger a new build anytime from the [Actions](https://github.com/nayefss16/TrollSign/actions) tab.

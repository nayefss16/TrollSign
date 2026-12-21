# TrollSign

On-device iOS IPA signer built in SwiftUI (iOS 15.0+) with `zsign`, supporting paid Apple Developer certificates (`.p12` + `.mobileprovision`) and replicating TrollStore's minimal native iOS interface and installation workflow.

## Features
- **Exact TrollStore Aesthetic**: Two-tab native iOS layout (`Apps` and `Settings`), Light & Dark Mode support, pull-to-refresh, pull-down search, swipe-to-delete, and centered `.ultraThinMaterial` status HUD.
- **Share Sheet & Document Import**: Opens `.ipa` files directly from Files, Safari, Telegram, or via `+` (`Install IPA File` / `Install from URL`).
- **On-Device Signing (`zsign`)**: Powered by C++17 `zsign` + OpenSSL 3.x with Bundle ID, Display Name, Version overrides, optional `.dylib` injection, Force Re-sign, and Provisioning Profile stripping.
- **Local HTTPS Installer (`itms-services://`)**: Built-in `SwiftNIO` + `NIOSSL` HTTPS server with `GET`, `HEAD`, and byte-range streaming, custom `.pem` TLS certificate import, Custom Manifest Server mode, and iOS background task keep-alive.
- **Keychain Security**: `.p12` certificate password is stored exclusively in iOS Keychain.
- **No Local Mac Required**: Uses `XcodeGen` (`project.yml`) and GitHub Actions (`macos-latest`) to automatically build and export `TrollSign.ipa`.

## Building via GitHub Actions
Push this repository to GitHub and open the **Actions** tab to download the generated `TrollSign.ipa` artifact (or trigger manually via **Run workflow**).

<div align="center">
  <img src="TrollSign/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png" alt="TrollSign App Icon" width="128" height="128" style="border-radius: 28px;" />
  <h1>TrollSign</h1>
  <p>On-device iOS IPA signer built in SwiftUI (iOS 15.0+) with a minimal native iOS interface.</p>
  <p>
    <a href="https://github.com/nayefss16/TrollSign/releases/latest">
      <img src="https://img.shields.io/badge/Download-TrollSign.ipa-007AFF?style=for-the-badge&logo=apple&logoColor=white" alt="Download TrollSign.ipa" />
    </a>
    <a href="https://github.com/nayefss16">
      <img src="https://img.shields.io/badge/Developer-nayefss16-181717?style=for-the-badge&logo=github&logoColor=white" alt="Developed by nayefss16" />
    </a>
  </p>
</div>

---

## Features
- **Native iOS Interface**: Clean two-tab layout (`Apps` and `Settings`), Light & Dark Mode support, pull-to-refresh, pull-down search, swipe-to-delete, and centered `.ultraThinMaterial` status HUD.
- **Home Screen Quick Actions**: Long-press the TrollSign icon to jump straight into **Sign IPA File** or **Install from URL**.
- **Share Sheet & Document Import**: Open `.ipa` files directly from Files, Safari, Telegram, or via `+` (`Install IPA File` / `Install from URL`).
- **One-Tap Sideload Certificate Support**:
  - Import `.zip` / `.esigncert` certificate bundles from Files or URL with automatic `.p12`, `.mobileprovision`, and password detection.
  - Automatic sideload provisioning profile detection for `.p12`-only users (or extract from any signed `.ipa`).
- **On-Device IPA Signing**: Supports Bundle ID, Display Name, and Version overrides, optional `.dylib` injection, Force Re-sign, and Provisioning Profile stripping.
- **Semi-Local & HTTPS Loopback Installer**: Built-in `SwiftNIO` + `NIOSSL` local server with zero-setup Semi-Local mode (`itms-services://`), custom `.pem` TLS certificate import, and background keep-alive.
- **Keychain Security**: Certificate passwords are stored exclusively in iOS Keychain.

## Download
Download the latest **`TrollSign.ipa`** directly from [Releases](https://github.com/nayefss16/TrollSign/releases/latest), or trigger a build from [Actions](https://github.com/nayefss16/TrollSign/actions).

---

<div align="center">
  <p><strong>© nayefss16</strong> — All rights reserved.</p>
</div>

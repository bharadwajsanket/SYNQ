# SYNQ 6.5.4 (Build 56)

A complete cross-platform release unifying **Universal Clipboard 2.0**, **Liquid Glass UI**, **Smart Android Share Sheet**, **Remote Directory Drive & Folder Selection**, **Fuzzy Settings Search**, and the new **SYNQ Brand Identity**.

## Major Changes

### New Functionality
- **Universal Clipboard 2.0:** Bidirectional cross-device clipboard sync for text, rich text, images, videos, PDFs, documents, and multi-file selections with sensitive-content filtering and echo-loop suppression.
- **Smart Android Share Sheet (`ShareTargetActivity`):** Instant single-destination background dispatch, compact Liquid Glass multi-device chooser, and nearby discovery fallback.
- **Remote Directory Drive & Folder Selector:** Quick-select storage drives and folders (`Downloads`, `Internal Storage`, `Documents`, `Pictures`, `DCIM`, and mounted external/SD/USB drives) with optional All Files Access (`MANAGE_EXTERNAL_STORAGE`) grant flow.
- **Fuzzy Settings Search:** Top-level fuzzy search bar in Android Settings and sidebar fuzzy search in macOS Settings.

### UI & Design Improvements
- **Liquid Glass Design System:** GPU-accelerated Liquid Glass navigation and surfaces on Android (`backdrop` v2.0.0) with a stationary floating navigation bar, plus a Control Center-inspired Liquid Glass popover with uniform sizing on macOS.
- **SYNQ Brand Identity:** New master vector identity (`brand/`), macOS Dock/Finder icon (`SYNQ.icns`), `22×18pt` monochrome template menu bar icon, and Android adaptive, monochrome, and notification icons.
- **Consolidated macOS `Updates & About`:** Single non-scrolling view with one `Check for Updates` action.

### Security & Privacy
- Hardware-backed `AndroidKeyStore` AES-GCM wrapping for persisted peer identity keys.
- Local-only encrypted Wi-Fi transport (no cloud accounts, no telemetry, no remote access/Tailscale dependencies).

## Installation

### macOS (macOS 13+)
1. Download `SYNQ-6.5.4-macOS.zip`.
2. Unzip and move `SYNQ.app` to `/Applications`.
3. Launch `SYNQ` from Applications or Spotlight.

### Android (Android 8.0+ / API 26+)
1. Download `SYNQ-6.5.4-Android.apk`.
2. Install the APK on your Android device (allow "Install unknown apps" if prompted).
3. Open `SYNQ` and pair with your Mac via QR scan.

## Known Limitations
- Microphone input forwarding into third-party Android apps during SYNQ View is restricted by Android OS sandboxing on non-rooted devices; phone calls are handled natively via Call Relay (`SYNQInCallService`).
- Browsing Android directories outside `Downloads` requires granting All Files Access in Android Settings.

## Release Artifacts & SHA-256 Checksums

| Artifact | Size | SHA-256 |
|---|---|---|
| `SYNQ-6.5.4-macOS.zip` | 4,107,261 bytes (3.9 MB) | `fb17893ae114aef6541d11090865942ac7788ba70265621d894373473160c94f` |
| `SYNQ-6.5.4-Android.apk` | 1,800,544 bytes (1.7 MB) | `fb52f410e0a04a1eb521ef3bd00f81c9a4394cdfe0ab11c58a965ce9c3fbe66f` |

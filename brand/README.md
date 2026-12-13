# SYNQ Brand Identity & Asset Guide

## Visual Concept
The SYNQ mark combines three core elements:
1. **MacBook silhouette** (left-center, lid + tapered base bar).
2. **Android smartphone silhouette** (right-foreground, rounded frame + top pill speaker cutout).
3. **Continuous S-shaped connecting ribbon** sweeping from inside the MacBook screen into the smartphone, representing live device-to-device continuity.

## Color Palette
- **Midnight Navy Base:** `#081224` → `#050B16`
- **Cyan Rim & Ribbon Crest:** `#00F0FF` / `#22D3EE`
- **Electric Blue Accent:** `#0284C7` / `#2563EB`
- **Glass Frame Highlight:** `#FFFFFF` → `#93C5FD`

## Master Vector Assets (`brand/`)
| File | Purpose |
|---|---|
| `synq-app-icon.svg` | Full-color rounded-square app icon composition (macOS Dock, Finder, Spotlight, marketing) |
| `synq-symbol-color.svg` | Full-color transparent-background symbol (About screens, onboarding, splash/hero) |
| `synq-symbol-mono-black.svg` | Monochrome black symbol (light-surface print/UI, Android themed base) |
| `synq-symbol-mono-white.svg` | Monochrome white symbol (dark-surface UI, Android status bar notification base) |
| `synq-menubar-connected.svg` | macOS menu bar template (18×18pt) — continuous S-ribbon |
| `synq-menubar-connecting.svg` | macOS menu bar template (18×18pt) — dashed/pulsing S-ribbon |
| `synq-menubar-disconnected.svg` | macOS menu bar template (18×18pt) — device outlines without ribbon |
| `synq-menubar-error.svg` | macOS menu bar template (18×18pt) — device outlines + restrained error dot |

## Platform Mapping
- **macOS App Icon:** `macos/Resources/AppIcon.iconset/*.png` & `macos/Resources/SYNQ.icns` + `makeSynqDeviceIcon(size:)` in `SYNQApp.swift`.
- **macOS Menu Bar:** `makeMenuBarIcon(state:)` in `macos/Sources/SYNQMac/MenuBarIcon.swift` (`isTemplate = true`).
- **Android Launcher & Adaptive Icon:** `res/values/colors.xml` (`synq_icon_background`), `res/drawable/ic_launcher_foreground.xml`, `res/drawable/ic_launcher_monochrome.xml`, `res/mipmap-*/ic_launcher*.png`.
- **Android Notification Glyph:** `res/drawable/ic_synq_notification.xml` (24×24dp monochrome white).

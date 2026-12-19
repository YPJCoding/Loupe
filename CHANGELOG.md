# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.1.0] - 2026-12-19

### Changed
- Redesigned the app icon as an original 4-group per-tile Liquid Glass 3×3 colorful app grid with a 1.24× optically magnified lens, tuned for both macOS 26 and macOS 27 (Light & Dark appearances).
- Updated the menu bar template icon to match the new 3×3 app grid + magnifier badge.
- Prevented long calculator expressions from truncating the trailing `· Return to copy` / `· 回车复制` hint.
- Added an inline shortcut reminder in Settings when the menu bar icon is hidden.

### Fixed
- **Calculator**: Fixed `Double` zero short-circuiting exact `Decimal` results (e.g. `1e20 + 1 - 1e20` and `(1e20 + 1 - 1e20) / 1e5`), and preserved `Decimal` precision for integer powers (e.g. `1.1^2 - 1.21 == 0`).
- **Search & Pinyin**: Fixed camelCase word splitting and space-insensitive filename matching (e.g. `we chat` matches `WeChat.app`) and added common polyphone candidates (e.g. `yinyue` / `wyyyy` matches 音乐).
- **Concurrency & System Integration**:
  - Replaced TOCTOU single-instance detection with an atomic `flock` lock file in Application Support;
  - Rewrote `AppIconCache` to extract `CGImage` on MainActor, downsample off-main with `CGContext`, key by `(path, scale)`, and guard against stale in-flight writes;
  - Hardened `EnglishInputSource` against rapid-Esc async TIS races and secure text input fields;
  - Restricted non-activating panel `performKeyEquivalent` forwarding to the Edit submenu so `⌘A/C/V/X/Z` work across keyboard layouts without triggering `⌘Q`;
  - Fixed `openSettings()` hide-reason race, drag-cancel focus stealing, login-item update race & `SMAppServiceErrorDomain` detection, English login-approval wrapping height, dark-mode shadow clipping, sparse Spotlight hotkey conflict detection, and scanner language-change / `nil`-mtime cache invalidation.
- **Build & Packaging**: Defaulted `App/build.sh` architecture to `$(uname -m)`, stopped `ictool` from modifying tracked `App/AppIcon.icns`, detected actual binary architectures via `lipo -archs` in `App/dist.sh`, and removed force-unwraps in `App/render_icon.swift`.

## [1.0.0] - 2026-12-19

### Added
- Native macOS 26 (Tahoe) Liquid Glass application launcher built with Swift 6 and AppKit, with zero third-party dependencies.
- Fast app search supporting English names, Chinese names, full Pinyin, Pinyin initials, multi-word boundaries, and frequency-weighted ranking.
- Built-in high-precision scientific calculator with inline evaluation and `Return` to copy.
- Draggable search bar with center/edge alignment guides and relative per-display position memory.
- Global toggle shortcut (`⌥ Space` / `⌘ Space` / `⌃ Space`) with live system shortcut conflict detection.
- Automatic English and Simplified Chinese localization following the macOS system language.
- Optional automatic switch to English input source on open, restoring the previous input source when dismissed.
- Settings panel with Launch at login, show/hide menu bar icon toggle, custom search folders (including symlink and Homebrew Cask support), and app version & project links.
- Single-instance guard to prevent duplicate processes from conflicting over the global hotkey.
- Release packaging script (`make dist`) producing `.zip`, `.dmg`, and `SHA256SUMS.txt`.

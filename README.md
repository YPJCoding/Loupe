# Loupe

**English** | [简体中文](README.zh-CN.md)

A lightweight, fast, zero-dependency native macOS application launcher built with Swift 6 and AppKit, crafted for macOS 26 Liquid Glass.

![Loupe App & Pinyin Search (Light & Dark)](docs/images/search.png)

## Features

- **Native Liquid Glass UI**: Built on `NSGlassEffectView` with custom rounded card elevation, adapting seamlessly to Light and Dark appearances with minimal memory footprint.
- **Fast App Search with Chinese Pinyin**: Matches English names, Chinese names, full Pinyin, Pinyin initials, and multi-word boundaries (e.g. `sz` matches *时钟* (Clock) / *系统设置* (System Settings)), ranked by match quality and launch frequency.
- **Built-in Scientific Calculator**: Evaluates math expressions inline with high precision — supports arithmetic, parentheses, powers, percentages, factorials, `sqrt`/`sin`/`cos`/`log`, and constants. Press `Return` to copy the result.
- **Built-in Clipboard History (Opt-in)**: Stores up to 200 text and image records locally with fuzzy & Pinyin search, HEX color swatches, pinning (`⌘⇧P`), deletion (`⌘⇧⌫`), centered Liquid Glass image preview (`Space`), and `Return` to paste plain text directly (`⇧Return` for original rich format). Strictly skips password managers, secure input fields, and file references; turning it off permanently wipes all stored history.
- **Draggable with Smart Alignment Guides**: Drag the search bar anywhere on screen with center/edge snap guides and automatic relative position memory across displays.
- **Thoughtful Productivity Details**:
  - Custom recordable global shortcuts for both App Search (default `⌥ Space`) and Clipboard History (default `⇧⌘V`) with live system & app conflict detection;
  - Automatic English & Simplified Chinese UI following your macOS system language;
  - Optional automatic switch to English input when opening App Search (automatically skipped in Clipboard mode), restoring your previous input source when dismissed;
  - Hideable menu bar icon (reopen anytime via shortcut, `⌘,`, or relaunching the app);
  - Native 3-tab Settings window (`General` / `Clipboard` / `About`), custom search folders, symlink & Homebrew Cask support, single-instance guard, and Launch at login.

## Previews

### Inline Calculator
![Loupe Calculator (Light & Dark)](docs/images/calculator.png)

### Settings
![Loupe Settings (Light & Dark)](docs/images/settings.png)

## Requirements

- **macOS 26 (Tahoe) or later**
- Apple Silicon (`arm64`) or Intel (`x86_64` via universal build)
- Building from source requires **Xcode 26** or **Command Line Tools for Swift 6.2**

## Installation

### Option 1: Download from Releases

Download the latest `.dmg` or `.zip` from GitHub **Releases** and drag `Loupe.app` into `/Applications` or `~/Applications`.

> **First-launch note for ad-hoc signed builds**: If the release build is not notarized with a paid Apple Developer ID, macOS Gatekeeper may block the first launch with an "unverified developer" or "damaged" prompt. Allow it once via either method:
> 1. Run in Terminal: `xattr -cr /Applications/Loupe.app` (or `~/Applications/Loupe.app`);
> 2. Or go to **System Settings → Privacy & Security** and click **Open Anyway**.

### Option 2: Build from Source

```bash
git clone https://github.com/YPJCoding/Loupe.git
cd Loupe

# Run unit tests and build the Release app bundle
make verify

# Build and atomically install to ~/Applications/Loupe.app
make install
```

Common build options:

```bash
# Install to /Applications
make install INSTALL_DIR=/Applications

# Package .zip, .dmg, and SHA256SUMS.txt for GitHub Releases
make dist VERSION=1.2.0

# Build a Universal Binary (arm64 + x86_64) release package
make dist VERSION=1.2.0 ARCHS="arm64 x86_64"

# Sign with a Developer ID certificate (automatically enables Hardened Runtime & timestamp)
make dist VERSION=1.2.0 APP_IDENTITY="Developer ID Application: Your Name (TEAMID)"
```

## Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `⌥ Space` (customizable in Settings) | Toggle App Search |
| `⇧⌘V` (opt-in, customizable in Settings) | Toggle Clipboard History |
| `↑` / `↓` / `Tab` / `⇧Tab` | Navigate results |
| `Return` | Launch app, copy calculation, or paste plain text from Clipboard History |
| `⇧Return` | Paste original rich format (Clipboard History) |
| `Space` | Preview selected image (Clipboard History with empty query) |
| `⌘⇧P` / `⌘⇧⌫` | Pin / Delete selected record (Clipboard History) |
| `⌘ ,` | Open Settings |
| `Esc` | Close image preview or dismiss Loupe |

## Project Structure

```text
├── App/                 # Info.plist, Liquid Glass icon assets, build & release scripts
├── Sources/
│   ├── LoupeCore/       # Framework-free core (search, Pinyin, calculator, clipboard policy, localization)
│   └── Loupe/           # AppKit launcher & clipboard UI, SQLite persistence, SwiftUI Settings, hotkeys
├── Tests/LoupeTests/    # Swift Testing unit test suites
├── Package.swift
└── Makefile
```

## License

Released under the [MIT License](LICENSE).

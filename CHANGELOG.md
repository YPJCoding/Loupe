# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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

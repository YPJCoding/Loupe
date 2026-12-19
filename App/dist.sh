#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/build/Loupe.app"
DIST_DIR="$ROOT_DIR/build/dist"

if [[ ! -d "$APP_DIR" ]]; then
    echo "Error: $APP_DIR not found. Run ./App/build.sh first." >&2
    exit 1
fi

VERSION="${VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_DIR/Contents/Info.plist")}"
BINARY_PATH="$APP_DIR/Contents/MacOS/Loupe"
ACTUAL_ARCHS=($(lipo -archs "$BINARY_PATH"))
if [[ ${#ACTUAL_ARCHS[@]} -gt 1 ]]; then
    ARCH_TAG="universal"
elif [[ ${#ACTUAL_ARCHS[@]} -eq 1 ]]; then
    ARCH_TAG="${ACTUAL_ARCHS[1]}"
else
    echo "Error: could not detect binary architectures in $BINARY_PATH" >&2
    exit 1
fi

BASE_NAME="Loupe-${VERSION}-${ARCH_TAG}"
ZIP_PATH="$DIST_DIR/${BASE_NAME}.zip"
DMG_PATH="$DIST_DIR/${BASE_NAME}.dmg"
SUMS_PATH="$DIST_DIR/SHA256SUMS.txt"

rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR"

# 1. Create macOS-safe zip archive preserving resource forks, symlinks, and code signatures
ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

# 2. Create compressed read-only DMG with /Applications drag-install link
DMG_STAGE="$(mktemp -d "${TMPDIR:-/tmp}/loupe-dmg.XXXXXX")"
trap 'rm -rf "$DMG_STAGE"' EXIT
ditto "$APP_DIR" "$DMG_STAGE/Loupe.app"
ln -s /Applications "$DMG_STAGE/Applications"

hdiutil create \
    -volname "Loupe" \
    -srcfolder "$DMG_STAGE" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >/dev/null

# 3. Generate SHA256 checksums
(
    cd "$DIST_DIR"
    shasum -a 256 "$(basename "$ZIP_PATH")" "$(basename "$DMG_PATH")" > "$(basename "$SUMS_PATH")"
)

echo "Created release artifacts in $DIST_DIR:"
ls -lh "$ZIP_PATH" "$DMG_PATH" "$SUMS_PATH"
cat "$SUMS_PATH"

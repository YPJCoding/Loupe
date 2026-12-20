#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT_DIR/build/Loupe.app"
CONTENTS_DIR="$APP_DIR/Contents"
PLIST_SRC="$ROOT_DIR/App/Info.plist"
ICON_SRC="$ROOT_DIR/App/AppIcon.icns"
ICON_COMPOSER_SRC="$ROOT_DIR/App/AppIcon.icon"
ASSETS_CAR_SRC="$ROOT_DIR/App/Assets.car"
ICON_RENDERER="$ROOT_DIR/App/render_icon.swift"
ICTOOL_BIN="/Applications/Icon Composer.app/Contents/Executables/ictool"
ARCHS_STR="${ARCHS:-$(uname -m)}"
IDENTITY="${APP_IDENTITY:--}"

cd "$ROOT_DIR"

plutil -lint "$PLIST_SRC" >/dev/null

TMP_WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/loupe-build.XXXXXX")"
trap 'rm -rf "$TMP_WORK_DIR"' EXIT

ARCH_LIST=(${=ARCHS_STR})
BINARIES=()
for arch in "${ARCH_LIST[@]}"; do
    swift build -c release --arch "$arch"
    bin_dir="$(swift build -c release --arch "$arch" --show-bin-path)"
    staged_bin="$TMP_WORK_DIR/Loupe-$arch"
    cp "$bin_dir/Loupe" "$staged_bin"
    BINARIES+=("$staged_bin")
done

rm -rf "$APP_DIR"
mkdir -p "$CONTENTS_DIR/MacOS" "$CONTENTS_DIR/Resources/en.lproj" "$CONTENTS_DIR/Resources/zh-Hans.lproj"

if [[ ${#BINARIES[@]} -eq 1 ]]; then
    install -m 755 "${BINARIES[1]}" "$CONTENTS_DIR/MacOS/Loupe"
else
    lipo -create "${BINARIES[@]}" -output "$CONTENTS_DIR/MacOS/Loupe"
    chmod 755 "$CONTENTS_DIR/MacOS/Loupe"
fi

cp "$PLIST_SRC" "$CONTENTS_DIR/Info.plist"
if [[ -n "${VERSION:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$CONTENTS_DIR/Info.plist"
fi
if [[ -n "${BUILD_NUMBER:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$CONTENTS_DIR/Info.plist"
elif git -C "$ROOT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    commit_count="$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || true)"
    if [[ -n "$commit_count" && "$commit_count" -gt 0 ]]; then
        /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $commit_count" "$CONTENTS_DIR/Info.plist"
    fi
fi

ACTOOL_BIN=""
if xcrun --find actool >/dev/null 2>&1; then
    ACTOOL_BIN="$(xcrun --find actool)"
elif [[ -x "/Applications/Xcode.app/Contents/Developer/usr/bin/actool" ]]; then
    ACTOOL_BIN="/Applications/Xcode.app/Contents/Developer/usr/bin/actool"
fi

if [[ -d "$ICON_COMPOSER_SRC" && -n "$ACTOOL_BIN" ]]; then
    ICON_OUT_DIR="$TMP_WORK_DIR/icon-actool"
    mkdir -p "$ICON_OUT_DIR"
    "$ACTOOL_BIN" "$ICON_COMPOSER_SRC" \
        --compile "$ICON_OUT_DIR" \
        --platform macosx \
        --minimum-deployment-target 26.0 \
        --target-device mac \
        --app-icon AppIcon \
        --output-partial-info-plist "$ICON_OUT_DIR/partial.plist" \
        --enable-on-demand-resources NO >/dev/null
    if [[ -f "$ICON_OUT_DIR/Assets.car" ]]; then
        cp "$ICON_OUT_DIR/Assets.car" "$CONTENTS_DIR/Resources/Assets.car"
        /usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$CONTENTS_DIR/Info.plist" >/dev/null 2>&1 || true
        /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$CONTENTS_DIR/Info.plist"
    fi
    if [[ -f "$ICON_OUT_DIR/AppIcon.icns" ]]; then
        cp "$ICON_OUT_DIR/AppIcon.icns" "$CONTENTS_DIR/Resources/AppIcon.icns"
    elif [[ -f "$ICON_SRC" ]]; then
        cp "$ICON_SRC" "$CONTENTS_DIR/Resources/AppIcon.icns"
    fi
elif [[ -f "$ASSETS_CAR_SRC" ]]; then
    cp "$ASSETS_CAR_SRC" "$CONTENTS_DIR/Resources/Assets.car"
    /usr/libexec/PlistBuddy -c "Delete :CFBundleIconName" "$CONTENTS_DIR/Info.plist" >/dev/null 2>&1 || true
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$CONTENTS_DIR/Info.plist"
    if [[ -f "$ICON_SRC" ]]; then
        cp "$ICON_SRC" "$CONTENTS_DIR/Resources/AppIcon.icns"
    fi
else
    RENDERED_ICON="$ICON_SRC"
    if [[ -d "$ICON_COMPOSER_SRC" && -x "$ICTOOL_BIN" && -f "$ICON_RENDERER" ]]; then
        if [[ ! -f "$ICON_SRC" ]] || [[ -n "$(find "$ICON_COMPOSER_SRC" -newer "$ICON_SRC" -print -quit 2>/dev/null)" ]]; then
            ICON_OUT_DIR="$TMP_WORK_DIR/icon-ictool"
            mkdir -p "$ICON_OUT_DIR"
            "$ICTOOL_BIN" "$ICON_COMPOSER_SRC" \
                --export-image \
                --output-file "$ICON_OUT_DIR/master.png" \
                --platform macOS \
                --rendition Default \
                --width 512 \
                --height 512 \
                --scale 2 \
                --design-generation 27 >/dev/null
            RENDERED_ICON="$ICON_OUT_DIR/AppIcon.icns"
            swift "$ICON_RENDERER" "$ICON_OUT_DIR/master.png" "$RENDERED_ICON"
        fi
    fi
    if [[ -f "$RENDERED_ICON" ]]; then
        cp "$RENDERED_ICON" "$CONTENTS_DIR/Resources/AppIcon.icns"
    fi
fi

printf 'APPL????' > "$CONTENTS_DIR/PkgInfo"

CODESIGN_ARGS=(--force --sign "$IDENTITY")
if [[ "$IDENTITY" != "-" ]]; then
    CODESIGN_ARGS+=(--options runtime --timestamp)
fi
codesign "${CODESIGN_ARGS[@]}" "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

echo "$APP_DIR"

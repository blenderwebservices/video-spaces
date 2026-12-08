#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

export LANG=en_US.UTF-8

APP_NAME="VideoSpaces"
SRC_DIR="$ROOT_DIR/macos_native/Sources"
OUT_DIR="$ROOT_DIR/build/macos_native"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$OUT_DIR/${APP_NAME}.app"
VERSION_FILE="$ROOT_DIR/VERSION_SEQ"
ENTITLEMENTS="$ROOT_DIR/macos_native/Release.entitlements"
ICONSET_SRC="$ROOT_DIR/macos/Runner/Assets.xcassets/AppIcon.appiconset"

# Compute next sequential version
if [ -f "$VERSION_FILE" ]; then
  PREV_VERSION="$(tr -d '[:space:]' < "$VERSION_FILE")"
else
  PREV_VERSION="0"
fi
if ! [[ "$PREV_VERSION" =~ ^[0-9]+$ ]]; then
  PREV_VERSION="0"
fi
SEQ_VERSION=$((PREV_VERSION + 1))

BUILD_YEAR="$(date +%Y)"
BUILD_MONTH="$(date +%m)"
BUILD_DAY="$(date +%d)"
BUILD_HOUR="$(date +%H%M)"
DMG_NAME="${APP_NAME}-${SEQ_VERSION}-${BUILD_YEAR}-${BUILD_MONTH}-${BUILD_DAY}-${BUILD_HOUR}.dmg"
mkdir -p "$DIST_DIR"
DMG_OUT="$DIST_DIR/$DMG_NAME"

echo "=== Build version: $SEQ_VERSION -> dist/$DMG_NAME ==="

if [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
  export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
echo "Using macOS SDK: $SDK_PATH"

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR" "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

SOURCES=(
  "$SRC_DIR/Models.swift"
  "$SRC_DIR/DatabaseService.swift"
  "$SRC_DIR/MediaEngine.swift"
  "$SRC_DIR/LibraryStore.swift"
  "$SRC_DIR/VideoCardView.swift"
  "$SRC_DIR/SidebarView.swift"
  "$SRC_DIR/VideoPlayerSheet.swift"
  "$SRC_DIR/MainWindowController.swift"
  "$SRC_DIR/main.swift"
)

echo "=== Compiling x86_64 slice (AppKit/AVFoundation/SQLite3, zero Metal) ==="
xcrun swiftc \
  -O \
  -whole-module-optimization \
  -module-name VideoSpaces \
  -sdk "$SDK_PATH" \
  -target x86_64-apple-macos12.0 \
  -framework Cocoa \
  -framework AVFoundation \
  -framework CoreMedia \
  -framework QuartzCore \
  -lsqlite3 \
  -Xlinker -dead_strip \
  -Xlinker -dead_strip_dylibs \
  "${SOURCES[@]}" \
  -o "$OUT_DIR/videospaces_x86_64"

echo "=== Compiling arm64 slice (AppKit/AVFoundation/SQLite3, zero Metal) ==="
xcrun swiftc \
  -O \
  -whole-module-optimization \
  -module-name VideoSpaces \
  -sdk "$SDK_PATH" \
  -target arm64-apple-macos12.0 \
  -framework Cocoa \
  -framework AVFoundation \
  -framework CoreMedia \
  -framework QuartzCore \
  -lsqlite3 \
  -Xlinker -dead_strip \
  -Xlinker -dead_strip_dylibs \
  "${SOURCES[@]}" \
  -o "$OUT_DIR/videospaces_arm64"

echo "=== Creating Universal Binary (x86_64 + arm64) ==="
lipo -create \
  "$OUT_DIR/videospaces_x86_64" \
  "$OUT_DIR/videospaces_arm64" \
  -output "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
rm -f "$OUT_DIR/videospaces_x86_64" "$OUT_DIR/videospaces_arm64"
xcrun strip -S -x "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
chmod +x "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"

echo "=== Verifying zero direct Metal dependency ==="
lipo -info "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
otool -L "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
if otool -L "$APP_BUNDLE/Contents/MacOS/${APP_NAME}" | grep -qiE "Metal\.framework|MetalKit\.framework"; then
  echo "ERROR: Metal.framework was unexpectedly linked!"
  exit 1
fi

echo "=== Building AppIcon.icns from assets/logo-videospaces.png ==="
ICONSET_TMP="$(mktemp -d /tmp/videospaces_iconset.XXXXXX)/AppIcon.iconset"
mkdir -p "$ICONSET_TMP"
cp "$ICONSET_SRC/app_icon_16.png"   "$ICONSET_TMP/icon_16x16.png"
cp "$ICONSET_SRC/app_icon_32.png"   "$ICONSET_TMP/icon_16x16@2x.png"
cp "$ICONSET_SRC/app_icon_32.png"   "$ICONSET_TMP/icon_32x32.png"
cp "$ICONSET_SRC/app_icon_64.png"   "$ICONSET_TMP/icon_32x32@2x.png"
cp "$ICONSET_SRC/app_icon_128.png"  "$ICONSET_TMP/icon_128x128.png"
cp "$ICONSET_SRC/app_icon_256.png"  "$ICONSET_TMP/icon_128x128@2x.png"
cp "$ICONSET_SRC/app_icon_256.png"  "$ICONSET_TMP/icon_256x256.png"
cp "$ICONSET_SRC/app_icon_512.png"  "$ICONSET_TMP/icon_256x256@2x.png"
cp "$ICONSET_SRC/app_icon_512.png"  "$ICONSET_TMP/icon_512x512.png"
cp "$ICONSET_SRC/app_icon_1024.png" "$ICONSET_TMP/icon_512x512@2x.png"
iconutil -c icns "$ICONSET_TMP" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$ICONSET_TMP")"

cp "$ROOT_DIR/macos_native/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $SEQ_VERSION" "$APP_BUNDLE/Contents/Info.plist"
printf "APPL????" > "$APP_BUNDLE/Contents/PkgInfo"

echo "=== Signing ${APP_NAME}.app bundle ==="
xattr -cr "$APP_BUNDLE"
SIGNING_IDENTITY="${SIGNING_IDENTITY:--}"
if [ "$SIGNING_IDENTITY" = "-" ]; then
  codesign --force --sign - --entitlements "$ENTITLEMENTS" "$APP_BUNDLE"
else
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" --entitlements "$ENTITLEMENTS" "$APP_BUNDLE"
fi
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE" 2>&1

echo "=== Creating compressed DMG with custom volume & Finder icon ==="
STAGE="$(mktemp -d /tmp/videospaces_dmg.XXXXXX)"
TMP_DMG="$OUT_DIR/tmp_${DMG_NAME}"
MOUNT_DIR=""
cleanup() {
  if [ -n "$MOUNT_DIR" ] && [ -d "$MOUNT_DIR" ]; then
    hdiutil detach "$MOUNT_DIR" -force >/dev/null 2>&1 || true
  fi
  rm -rf "$STAGE" "$TMP_DMG"
}
trap cleanup EXIT

ditto "$APP_BUNDLE" "$STAGE/${APP_NAME}.app"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG_OUT" "$TMP_DMG"
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGE" \
  -ov \
  -fs HFS+ \
  -format UDRW \
  "$TMP_DMG"

ICON_ICNS="$APP_BUNDLE/Contents/Resources/AppIcon.icns"
if [ -f "$ICON_ICNS" ]; then
  ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$TMP_DMG")"
  MOUNT_DIR="$(echo "$ATTACH_OUT" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"
  if [ -n "$MOUNT_DIR" ] && [ -d "$MOUNT_DIR" ]; then
    cp "$ICON_ICNS" "$MOUNT_DIR/.VolumeIcon.icns"
    if command -v SetFile &>/dev/null; then
      SetFile -a V "$MOUNT_DIR/.VolumeIcon.icns" || true
      SetFile -a C "$MOUNT_DIR" || true
    fi
    sync
    hdiutil detach "$MOUNT_DIR" >/dev/null
    MOUNT_DIR=""
  fi
fi

hdiutil convert "$TMP_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_OUT"

# Apply custom icon to the .dmg file itself in Finder
if [ -f "$ICON_ICNS" ]; then
  swift - "$ICON_ICNS" "$DMG_OUT" <<'SWIFT'
import Cocoa
let iconPath = CommandLine.arguments[1]
let dmgPath = CommandLine.arguments[2]
if let img = NSImage(contentsOfFile: iconPath) {
    _ = NSWorkspace.shared.setIcon(img, forFile: dmgPath, options: [])
}
SWIFT
fi

printf "%s\n" "$SEQ_VERSION" > "$VERSION_FILE"

hdiutil verify "$DMG_OUT"
ls -lh "$APP_BUNDLE/Contents/MacOS/${APP_NAME}" "$DMG_OUT"
shasum -a 256 "$DMG_OUT"
echo "=== DMG ready: $DMG_OUT ==="

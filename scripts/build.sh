#!/usr/bin/env bash
# Builds build/UnsplashWallpaper.app
#   ARCHS="arm64 x86_64" for a universal binary (needs full Xcode); default: this Mac's arch.
set -euo pipefail
cd "$(dirname "$0")/.."

APP=UnsplashWallpaper
VERSION="${VERSION:-1.0.0}"
ARCHS="${ARCHS:-$(uname -m)}"

ARCH_FLAGS=()
for a in $ARCHS; do ARCH_FLAGS+=(--arch "$a"); done

swift build -c release "${ARCH_FLAGS[@]}"
BIN_DIR="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)"

BUNDLE="build/$APP.app"
rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp "$BIN_DIR/$APP" "$BUNDLE/Contents/MacOS/$APP"
sed "s/__VERSION__/$VERSION/g" Resources/Info.plist > "$BUNDLE/Contents/Info.plist"

# Ad-hoc signature (no Apple Developer account needed).
codesign --force --sign - "$BUNDLE"

echo "Built $BUNDLE ($ARCHS, v$VERSION)"

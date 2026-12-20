#!/usr/bin/env bash
# Packs build/UnsplashWallpaper.app into build/UnsplashWallpaper-<version>.dmg
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-1.0.0}"
STAGE="build/dmg"
rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R build/UnsplashWallpaper.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"

DMG="build/UnsplashWallpaper-$VERSION.dmg"
rm -f "$DMG"
hdiutil create -volname "Unsplash Wallpaper" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
echo "Created $DMG"

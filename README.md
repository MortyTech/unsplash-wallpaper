# Unsplash Wallpaper

A small macOS menu bar app that changes your desktop wallpaper with photos from Unsplash.

- Pick one or more categories, or your own keywords
- Separate refresh intervals on power adapter and on battery
- Pause and resume from the menu, optional pause in Low Power Mode
- Keeps only the last 10 wallpaper files (configurable in Settings)
- Favorites: keep the photos you like and return to them from the menu
- Go back to the previous wallpaper; only its link is saved, and the image is downloaded again if needed
- Show on All Spaces: restarts the macOS wallpaper service after each change, because macOS has no public API for that switch; the new photo fades in on top to hide the restart
- Launch at login, "Next Wallpaper" shortcut, photographer credit
- macOS 13 Ventura or later, Apple silicon and Intel

## Setup

1. Create a free app at https://unsplash.com/oauth/applications and copy its **Access Key**.
2. Open the app → menu bar icon → **Settings…** → paste the key.

The free (demo) key allows 50 requests per hour, which is plenty for hourly changes.

## Download

Get the DMG from the **Releases** page.

The app is not notarized, so macOS blocks it the first time. After dragging it to Applications:

```bash
xattr -dr com.apple.quarantine /Applications/UnsplashWallpaper.app
```

or open it once, then go to **System Settings → Privacy & Security → Open Anyway**.

## Build locally

Needs Xcode or the Command Line Tools (`xcode-select --install`).

```bash
./scripts/build.sh                 # builds build/UnsplashWallpaper.app
open build/UnsplashWallpaper.app   # run it
./scripts/make-dmg.sh              # optional: build/UnsplashWallpaper-1.0.0.dmg
```

Universal binary (needs full Xcode): `ARCHS="arm64 x86_64" ./scripts/build.sh`

## Release

Releases are built and published from a Mac, not by GitHub Actions. Commit and push to `main`, then:

```bash
./scripts/release.sh 1.0.14
```

It uses the GitHub token git has saved for this repo (fine-grained, **Contents: read and write**).

## License

[MIT](LICENSE)

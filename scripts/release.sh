#!/usr/bin/env bash
# Builds a universal DMG on this Mac and publishes it as a GitHub release of the pushed main branch.
#   ./scripts/release.sh 1.0.14
# Signs in with the GitHub token git already uses for this repo (needs Contents: read and write).
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-}"
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Usage: $0 <version>, e.g. 1.0.14" >&2; exit 2; }
TAG="v$VERSION"
REPO="$(git remote get-url origin | sed -E 's#^(https://github.com/|git@github.com:)##; s#\.git$##')"
API="https://api.github.com/repos/$REPO"

# Release exactly what is on GitHub.
[[ -z "$(git status --porcelain)" ]] || { echo "Commit your changes first." >&2; exit 1; }
SHA="$(git rev-parse HEAD)"
[[ "$(git ls-remote origin refs/heads/main | cut -f1)" == "$SHA" ]] || { echo "Push HEAD to main first." >&2; exit 1; }
[[ -z "$(git ls-remote origin "refs/tags/$TAG")" ]] || { echo "$TAG already exists." >&2; exit 1; }

TOKEN="$(printf 'protocol=https\nhost=github.com\n\n' | GIT_TERMINAL_PROMPT=0 git credential fill | sed -n 's/^password=//p')"
[[ -n "$TOKEN" ]] || { echo "git has no saved GitHub token." >&2; exit 1; }

# The token goes through stdin, so it does not show up in the process list.
api() {
  printf 'header = "Authorization: Bearer %s"\n' "$TOKEN" |
    curl --config - --silent --show-error --fail-with-body \
      -H "Accept: application/vnd.github+json" "$@"
}
field() { python3 -c 'import json, sys; print(json.load(sys.stdin)[sys.argv[1]])' "$1"; }

export VERSION ARCHS="arm64 x86_64"
./scripts/build.sh
./scripts/make-dmg.sh
DMG="build/UnsplashWallpaper-$VERSION.dmg"
hdiutil verify -quiet "$DMG"

# A draft until the DMG is uploaded, so a failed upload never leaves an empty public release.
BODY="$(printf '{"tag_name":"%s","name":"%s","target_commitish":"%s","draft":true,"generate_release_notes":true}' "$TAG" "$TAG" "$SHA")"
ID="$(api -X POST "$API/releases" -d "$BODY" | field id)"
echo "Created draft release $ID"
api -X POST "https://uploads.github.com/repos/$REPO/releases/$ID/assets?name=$(basename "$DMG")" \
  -H "Content-Type: application/x-apple-diskimage" --data-binary "@$DMG" > /dev/null
api -X PATCH "$API/releases/$ID" -d '{"draft":false,"make_latest":"true"}' | field html_url

#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
./script/build_and_run.sh --build-only
name="$(plutil -extract CFBundleDisplayName raw script/Info.plist)"
version="$(plutil -extract CFBundleShortVersionString raw script/Info.plist)"
executable="$(plutil -extract CFBundleExecutable raw script/Info.plist)"
arch="$(lipo -archs "dist/$name.app/Contents/MacOS/$executable" | tr ' ' '-')"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/volume"
ditto "dist/$name.app" "$stage/volume/$name.app"
cp LICENSE THIRD_PARTY_NOTICES.md "$stage/volume/"
ln -s /Applications "$stage/volume/Applications"
asset_name="$(printf '%s' "$name" | tr -d '()' | tr ' ' '-')"
output="dist/$asset_name-$version-macOS-$arch.dmg"
hdiutil create -quiet -volname "$name" -srcfolder "$stage/volume" -format UDZO "$stage/release.dmg"
hdiutil verify -quiet "$stage/release.dmg"
mv "$stage/release.dmg" "$output"
echo "$output"

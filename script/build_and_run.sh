#!/bin/bash
set -euo pipefail
mode="${1:---run}"
case "$mode" in --build-only|--run) ;; *) echo 'Use --run or --build-only' >&2; exit 2 ;; esac
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
mkdir -p .cache/clang .cache/swiftpm
export CLANG_MODULE_CACHE_PATH="$root/.cache/clang"
export SWIFTPM_MODULECACHE_OVERRIDE="$root/.cache/clang"
swift build -c release --disable-sandbox --cache-path "$root/.cache/swiftpm"
bin="$(swift build -c release --disable-sandbox --cache-path "$root/.cache/swiftpm" --show-bin-path)"
app_name="$(plutil -extract CFBundleDisplayName raw script/Info.plist)"
executable="$(plutil -extract CFBundleExecutable raw script/Info.plist)"
app="$root/dist/$app_name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/PhantomStudio" "$app/Contents/MacOS/$executable"
ditto "$bin/PhantomStudio_PhantomStudio.bundle" "$app/Contents/Resources/PhantomStudio_PhantomStudio.bundle"
cp Sources/PhantomStudio/Resources/* "$app/Contents/Resources/"
icon_source="script/Phantom.icon"
light_icon="$icon_source/Assets/Light.svg"
if [[ ! -f .cache/Phantom.icns || script/make-icon.swift -nt .cache/Phantom.icns || "$light_icon" -nt .cache/Phantom.icns ]]; then
    swift -module-cache-path "$CLANG_MODULE_CACHE_PATH" script/make-icon.swift "$light_icon" .cache/Phantom.iconset
    iconutil -c icns .cache/Phantom.iconset -o .cache/Phantom.icns
fi
cp .cache/Phantom.icns "$app/Contents/Resources/"
if [[ -x "$(xcode-select -p)/usr/bin/ictool" ]]; then
    icon_catalog=".cache/IconAssets/Assets.car"
    if [[ ! -f "$icon_catalog" || "$light_icon" -nt "$icon_catalog" || "$icon_source/Assets/Dark.svg" -nt "$icon_catalog" || "$icon_source/icon.json" -nt "$icon_catalog" ]]; then
        mkdir -p .cache/IconAssets
        xcrun actool "$icon_source" --compile .cache/IconAssets --app-icon Phantom \
            --output-partial-info-plist .cache/IconAssets.partial.plist --platform macosx \
            --minimum-deployment-target 14.0 --target-device mac --warnings --notices --output-format human-readable-text
    fi
    cp "$icon_catalog" "$app/Contents/Resources/"
fi
cp LICENSE THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
cp script/Info.plist "$app/Contents/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
# In-place builds otherwise retain the bundle date from its first packaging.
touch "$app"
if [[ "$mode" == --run ]]; then open "$app"; fi

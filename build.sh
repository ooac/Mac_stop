#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

app="build/更新开关.app"
icons="build/AppIcon.iconset"
iconFile=$(plutil -extract CFBundleIconFile raw Resources/Info.plist)

rm -rf "$app" "$icons"
mkdir -p "$icons" "$app/Contents/MacOS" "$app/Contents/Resources"

cp Resources/Info.plist "$app/Contents/"
cp Resources/*.svg "$app/Contents/Resources/"

for size in 16 32 128 256 512; do
    for scale in 1 2; do
        suffix=""
        if [[ $scale == 2 ]]; then suffix="@2x"; fi
        sips -s format png -z "$((size * scale))" "$((size * scale))" Resources/AppIcon.png \
            --out "$icons/icon_${size}x${size}${suffix}.png" >/dev/null
    done
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/$iconFile"

swiftc -target arm64-apple-macos14.0 \
    -import-objc-header Sources/Notify.h \
    -parse-as-library \
    -O \
    Sources/*.swift \
    -o "$app/Contents/MacOS/UpdateSwitch"

codesign --force --sign - "$app"
codesign --verify --strict "$app"
touch "$app"

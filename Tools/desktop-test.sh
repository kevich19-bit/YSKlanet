#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/Previews
case "${1:---sandbox}" in
  --sandbox) name=Sandbox; flags=(); sig=(--entitlements Resources/Planet.entitlements) ;;
  --previews) name=Previews; flags=(-D EDGE_PREVIEWS); sig=() ;;
  *) exit 64 ;;
esac
Tools/windows.sh "$name"
app=".build/Edge$name.app"
ditto ".build/$name/YSKlanet Windows.app" ".build/YSKlanet Windows.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
mkdir -p "$app/Contents/Resources/Fonts"
cp Resources/Fonts/*.ttf Resources/Fonts/*-OFL.txt "$app/Contents/Resources/Fonts/"
if [[ "$name" == Sandbox ]]; then
    ditto ".build/$name/YSKlanet Windows.app" "$app/Contents/Helpers/YSKlanet Windows.app"
fi
# Cross-language fixture generated entirely from synthetic records in an isolated directory.
fixture="$(mktemp -d "$PWD/.build/receipts.XXXXXXXX")"
receipt() { python3 -I -B Tools/activity.py --folder "$fixture" "$@"; }
receipt init
receipt emit render cut running --units 42 100 --label 'Монтаж'
receipt emit generation image running --units 2 3
receipt emit build app complete
printf '%s' '{"hook_event_name":"Stop","session_id":"fixture7","text":"UNSHARED"}' | receipt hook codex
printf '%s' '{"hook_event_name":"PermissionRequest","session_id":"fixture7"}' | receipt hook claude
cp "$fixture/activity.json" "$app/Contents/Resources/fixture7.json"
# Avoid registering a second Services menu provider for a test bundle.
plutil -remove NSServices "$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string "studio.ysk.edge.test.v7.$name" "$app/Contents/Info.plist"
cp ".build/$name/Windows.sha256" Resources/*.png Resources/*.icns Resources/PrivacyInfo.xcprivacy "$app/Contents/Resources/"
xcrun swiftc -module-cache-path .build/modules -parse-as-library -swift-version 6 -warnings-as-errors -whole-module-optimization -Onone \
   -target "$(uname -m)-apple-macosx14.0" -D EDGE_TESTS ${flags[@]+"${flags[@]}"} \
   -import-objc-header Sources/DeviceVitalsNVMe.h Sources/*.swift Tests/DesktopTests.swift Tests/WorkspaceTests.swift Tests/SevenTests.swift Tests/EffectsPreview.swift Tests/ConsoleTests.swift Tests/MediaTests.swift Tests/LightTests.swift Tests/StudioTests.swift Tests/BackgroundTests.swift -o "$app/Contents/MacOS/YSKlanet"
codesign --force --sign - --timestamp=none --options runtime ${sig[@]+"${sig[@]}"} "$app"
codesign --verify --strict "$app"
"$app/Contents/MacOS/YSKlanet"

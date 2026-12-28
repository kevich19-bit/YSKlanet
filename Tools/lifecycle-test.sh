#!/bin/bash
# Isolated release-mode test for notifications that may arrive off the main thread.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/modules
app=".build/EdgeLifecycle.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Fonts"
cp Resources/Info.plist "$app/Contents/"
plutil -remove NSServices "$app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string studio.ysk.edge.test.v7.lifecycle "$app/Contents/Info.plist"
cp Resources/Fonts/*.ttf Resources/Fonts/*-OFL.txt "$app/Contents/Resources/Fonts/"
cp Resources/*.png Resources/Planet.icns Resources/PrivacyInfo.xcprivacy "$app/Contents/Resources/"
xcrun swiftc -module-cache-path .build/modules -parse-as-library -swift-version 6 -warnings-as-errors \
    -whole-module-optimization -O -target "$(uname -m)-apple-macosx14.0" -D EDGE_TESTS \
    -import-objc-header Sources/DeviceVitalsNVMe.h Sources/*.swift Tests/LifecycleTests.swift -o "$app/Contents/MacOS/YSKlanet"
codesign --force --sign - --timestamp=none --options runtime --entitlements Resources/Planet.entitlements "$app"
codesign --verify --strict "$app"
"$app/Contents/MacOS/YSKlanet"

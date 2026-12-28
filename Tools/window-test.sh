#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/Previews .build/modules
app=".build/YSKControlsTest.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources/Fonts"
cp Windows/Info.plist "$app/Contents/"
plutil -replace CFBundleIdentifier -string studio.ysk.planet.controltest "$app/Contents/Info.plist"
cp Resources/Planet.icns Windows/PrivacyInfo.xcprivacy "$app/Contents/Resources/"
cp Resources/Fonts/*.ttf Resources/Fonts/*-OFL.txt "$app/Contents/Resources/Fonts/"
Tools/mix-test.sh
Tools/telemetry-test.sh
xcrun clang -mmacosx-version-min=14.0 -std=c17 -Wall -Wextra -Werror -O2 -c Windows/MixCore.c -o .build/test-mixer.o
xcrun swiftc -module-cache-path .build/modules -parse-as-library -swift-version 6 -warnings-as-errors \
    -target "$(uname -m)-apple-macosx14.0" -D CONTROL_TESTS -D CONTROL_PREVIEWS \
    -import-objc-header Windows/LocalPorts.h Sources/PlanetType.swift Sources/DeviceVitals.swift Sources/InputPolicy.swift \
    Sources/WindowLayout.swift Windows/*.swift Tests/ControlTests.swift .build/test-mixer.o -framework CoreAudio -framework AudioToolbox -framework IOKit -o "$app/Contents/MacOS/OrbitWindows"
codesign --force --sign - --timestamp=none --options runtime "$app"
codesign --verify --strict "$app"
"$app/Contents/MacOS/OrbitWindows"

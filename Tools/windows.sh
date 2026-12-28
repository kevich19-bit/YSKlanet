#!/bin/bash
set -euo pipefail
# A locale-dependent Swift file order changes whole-module optimization and signatures.
unset LC_ALL
export LC_COLLATE=C LC_CTYPE=en_US.UTF-8
cd "$(dirname "$0")/.."
umask 022
mkdir -p .build
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
case "$1" in
  Debug|Sandbox|Previews) archs=("$(uname -m)"); opt=(-Onone);;
  Release) archs=(arm64 x86_64); opt=(-O -whole-module-optimization);;
  *) exit 64;;
esac
out=".build/$1"
app="$out/YSKlanet Windows.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Windows/Info.plist "$app/Contents/"
mkdir -p "$app/Contents/Resources/Fonts"
cp Resources/Fonts/*.ttf Resources/Fonts/*-OFL.txt "$app/Contents/Resources/Fonts/"
cp Resources/Planet.icns Windows/PrivacyInfo.xcprivacy "$app/Contents/Resources/"
bins=()
for arch in "${archs[@]}"; do
  bin="$out/arrange-$arch"
  xcrun clang -target "$arch-apple-macosx14.0" -std=c17 -Wall -Wextra -Werror -O2 \
    -c Windows/MixCore.c -o "$out/mixer-$arch.o"
  xcrun swiftc -parse-as-library -swift-version 6 -warnings-as-errors -module-name OrbitWindows \
    -target "$arch-apple-macosx14.0" "${opt[@]}" -import-objc-header Windows/LocalPorts.h Sources/PlanetType.swift Sources/DeviceVitals.swift Sources/InputPolicy.swift Sources/WindowLayout.swift Windows/*.swift "$out/mixer-$arch.o" -framework CoreAudio -framework AudioToolbox -framework IOKit -o "$bin"
  bins+=("$bin")
done
exe="$app/Contents/MacOS/OrbitWindows"
xcrun lipo -create "${bins[@]}" -output "$exe"
if [[ "$1" == Release ]]; then xcrun strip -x "$exe"; fi
codesign --force --sign - --timestamp=none --options runtime "$app"
codesign --verify --strict --all-architectures --verbose=2 "$app"
shasum -a 256 "$exe" "$app/Contents/Info.plist" "$app/Contents/_CodeSignature/CodeResources" | awk '{print $1}' > "$out/Windows.sha256"

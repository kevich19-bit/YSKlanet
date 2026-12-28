#!/bin/bash
set -euo pipefail
# A locale-dependent Swift file order changes whole-module optimization and signatures.
unset LC_ALL
export LC_COLLATE=C LC_CTYPE=en_US.UTF-8
cd "$(dirname "$0")/.."
umask 022
mkdir -p .build Release
export CLANG_MODULE_CACHE_PATH="$PWD/.build/modules"
case "${1:---universal}" in
  --debug) archs=("$(uname -m)"); name=Debug; opt=(-Onone -g) ;;
  --universal) archs=(arm64 x86_64); name=Release; opt=(-O -whole-module-optimization) ;;
  *) echo "usage: $0 [--debug | --universal]" >&2; exit 64 ;;
esac
Tools/windows.sh "$name"
out=".build/$name"
mkdir -p "$out"
app="$out/YSKlanet.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/Info.plist "$app/Contents/"
if [[ "$name" == Release ]]; then
    for language in ru en; do
        mkdir -p "$app/Contents/Resources/$language.lproj"
        cp "Resources/$language.lproj/ServicesMenu.strings" "$app/Contents/Resources/$language.lproj/"
    done
else
    plutil -remove NSServices "$app/Contents/Info.plist"
fi
mkdir -p "$app/Contents/Resources/Fonts"
cp Resources/Fonts/*.ttf Resources/Fonts/*-OFL.txt "$app/Contents/Resources/Fonts/"
cp Resources/*.png "$app/Contents/Resources/"
cp Resources/Planet.icns Resources/PrivacyInfo.xcprivacy "$out/Windows.sha256" "$app/Contents/Resources/"
bins=()
for arch in "${archs[@]}"; do
  echo "Building $arch ($name)"
  bin="$out/edge-$arch"
  xcrun swiftc -parse-as-library -swift-version 6 -warnings-as-errors -module-name YSKlanet \
    -target "$arch-apple-macosx14.0" "${opt[@]}" -import-objc-header Sources/DeviceVitalsNVMe.h Sources/*.swift -o "$bin"
  bins+=("$bin")
done
xcrun lipo -create "${bins[@]}" -output "$app/Contents/MacOS/YSKlanet"
if [[ "$name" == Release ]]; then xcrun strip -x "$app/Contents/MacOS/YSKlanet"; fi
codesign --force --sign - --timestamp=none --options runtime --entitlements Resources/Planet.entitlements "$app"
codesign --verify --strict --all-architectures --verbose=2 "$app"
if [[ "$name" == Release ]]; then
  ditto "$app" "Release/YSKlanet.app"
  ditto "$out/YSKlanet Windows.app" "Release/YSKlanet Windows.app"
  codesign --verify --strict --all-architectures "Release/YSKlanet Windows.app"
  codesign --verify --strict --all-architectures "Release/YSKlanet.app"
fi
echo "Ready: $app"

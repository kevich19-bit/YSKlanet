#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="Release/YSKlanet.app"
version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - Resources/Info.plist)
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then echo "Invalid version" >&2; exit 64; fi
if [[ -n "$(git status --porcelain --untracked-files=normal)" ]]; then
  echo "Commit or set aside changes before packaging a release." >&2; exit 1
fi
python3 Tools/verify.py "$app"
src="YSKlanet-$version-source.zip"
bin="YSKlanet-$version-macOS-local.zip"
tmp="$(mktemp -d "$PWD/.build/package.XXXXXX")"
git archive --format=zip --prefix="YSKlanet-$version/" -o "$tmp/$src" HEAD
(cd Release && /usr/bin/zip -q -X -r "$tmp/$bin" "YSKlanet.app" "YSKlanet Windows.app" -x '*/.DS_Store')
/usr/bin/unzip -tq "$tmp/$src"
/usr/bin/unzip -q "$tmp/$bin" -d "$tmp"
/usr/bin/codesign --verify --strict --all-architectures --verbose=2 "$tmp/YSKlanet.app"
/usr/bin/codesign --verify --strict --all-architectures --verbose=2 "$tmp/YSKlanet Windows.app"
cmp "$tmp/YSKlanet Windows.app/Contents/MacOS/OrbitWindows" "Release/YSKlanet Windows.app/Contents/MacOS/OrbitWindows"
cmp "$tmp/YSKlanet.app/Contents/MacOS/YSKlanet" "$app/Contents/MacOS/YSKlanet"
mv "$tmp/$src" "$tmp/$bin" Release/
(cd Release && /usr/bin/shasum -a 256 "$src" "$bin" > SHA256SUMS && /usr/bin/shasum -a 256 -c SHA256SUMS)
echo "Local distribution only. Source ZIP is the public candidate."

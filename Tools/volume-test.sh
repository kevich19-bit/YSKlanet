#!/bin/bash
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
if [[ "$#" != 1 || "$1" != "--fixtures" ]]; then
    echo "Usage: Tools/volume-test.sh --fixtures (mounts and detaches two temporary read-only disk images)" >&2
    exit 64
fi
mkdir -p .build/modules
dir="$(mktemp -d "$PWD/.build/VolumeQA.XXXXXXXX")"
xcrun swiftc -module-cache-path .build/modules -parse-as-library -swift-version 6 -warnings-as-errors \
    Sources/DiskImageID.swift Tests/ImageFixture.swift -o "$dir/query"
probe() (
    set -euo pipefail
    local fs="$1"
    local title="YSK-SAMPLE-$(uuidgen | cut -c1-10)"
    local vol="/Volumes/$title"
    local folder="$dir/$title"
    test ! -e "$vol"
    mkdir "$folder"
    printf %s "$title" > "$folder/fixture.txt"
    echo "Testing local fixture $fs"
    hdiutil create -quiet -fs "$fs" -format UDZO -volname "$title" -srcfolder "$folder" "$folder.dmg"
    function detach_fixture {
        if test -f "$vol/fixture.txt" && cmp -s "$vol/fixture.txt" "$folder/fixture.txt"; then
            hdiutil detach "$vol"
        fi
    }
    trap detach_fixture EXIT
    hdiutil attach -quiet -nobrowse -readonly -noautoopen "$folder.dmg"
    "$dir/query" "$title"
)
probe HFS+
probe APFS

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
icon=.build/Planet.iconset
mkdir -p "$icon"
for n in 16 32 128 256 512; do
  sips -z "$n" "$n" Resources/Planet.png --out "$icon/icon_${n}x${n}.png" >/dev/null
  sips -z "$((n*2))" "$((n*2))" Resources/Planet.png --out "$icon/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns -o "Resources/Planet.icns" "$icon"

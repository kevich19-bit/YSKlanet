#!/bin/bash
# Optional. Release builds use the inspected PNGs in Resources.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
xcrun swiftc -module-cache-path .build/modules -parse-as-library -swift-version 6 -warnings-as-errors -O -target "$(uname -m)-apple-macosx14.0" Sources/PlanetMetal.swift Tools/RenderPlanet.swift -o .build/RenderPlanet
.build/RenderPlanet .build/PlanetProofs --proofs
cp .build/PlanetProofs/{Planet,PlanetStill}.png Resources/
Tools/icon.sh

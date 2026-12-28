#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
xcrun swiftc -module-cache-path .build/modules -parse-as-library -swift-version 6 -warnings-as-errors \
    -target "$(uname -m)-apple-macosx14.0" Sources/Core.swift Sources/Design.swift Sources/Perimeter.swift Sources/ProjectKit.swift Sources/ScheduleKit.swift Sources/ProjectPacket.swift Sources/PlanTemplate.swift Sources/TurnKit.swift \
    Tests/CoreTests.swift Tests/DesignTests.swift Tests/ProjectTests.swift -o .build/tests
.build/tests
xcrun swiftc -module-cache-path .build/modules -parse-as-library -swift-version 6 -warnings-as-errors \
    -target "$(uname -m)-apple-macosx14.0" Sources/WindowLayout.swift Tests/LayoutTests.swift -o .build/geometry
.build/geometry
xcrun swiftc -module-cache-path .build/modules -parse-as-library -swift-version 6 -warnings-as-errors \
    -target "$(uname -m)-apple-macosx14.0" Sources/WindowLayout.swift Sources/InputPolicy.swift Tests/InputTests.swift -o .build/input-tests
.build/input-tests
xcrun swiftc -module-cache-path .build/modules -parse-as-library -swift-version 6 -warnings-as-errors \
    -target "$(uname -m)-apple-macosx14.0" Sources/PlanetFlight.swift Tests/PlanetTests.swift -o .build/planet-tests
.build/planet-tests
xcrun swiftc -module-cache-path .build/modules -parse-as-library -swift-version 6 -warnings-as-errors \
    -target "$(uname -m)-apple-macosx14.0" Sources/EnergyPolicy.swift Tests/EnergyPolicyTests.swift -o .build/energy-tests
.build/energy-tests

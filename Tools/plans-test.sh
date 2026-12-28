#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/modules
xcrun swiftc -module-cache-path .build/modules -parse-as-library -swift-version 6 -warnings-as-errors \
    -target "$(uname -m)-apple-macosx14.0" Sources/Core.swift Sources/Design.swift Sources/Perimeter.swift \
    Sources/ProjectKit.swift Sources/ScheduleKit.swift Sources/ProjectPacket.swift Sources/PlanTemplate.swift \
    Sources/TurnKit.swift Tests/SamplePlans.swift -o .build/plan-test
.build/plan-test

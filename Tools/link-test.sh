#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
# Peripherals.swift is deliberately absent. The executable has no system reader.
xcrun swiftc -module-cache-path .build/modules-link -parse-as-library -swift-version 6 -warnings-as-errors \
    -target "$(uname -m)-apple-macosx14.0" Sources/LinkTotals.swift Tests/LinkTotalsTests.swift -o .build/link-tests
.build/link-tests

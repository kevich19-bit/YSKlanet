#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
xcrun swiftc -module-cache-path .build/modules -parse-as-library -swift-version 6 -whole-module-optimization -Onone -warnings-as-errors \
    -target "$(uname -m)-apple-macosx14.0" -D EDGE_TESTS -import-objc-header Sources/DeviceVitalsNVMe.h Sources/*.swift Tests/StateStress.swift -o .build/StateStress
.build/StateStress

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
xcrun swiftc -module-cache-path .build/modules -parse-as-library -swift-version 6 -warnings-as-errors \
    -import-objc-header Sources/DeviceVitalsNVMe.h -target "$(uname -m)-apple-macosx14.0" Sources/DeviceVitals.swift Tests/DeviceVitalsTests.swift \
    -o .build/vitals-tests
.build/vitals-tests

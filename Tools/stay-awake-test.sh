#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
# Compile only the session and a fake driver. This test never links the app or the IOKit driver.
xcrun swiftc -module-cache-path .build/modules-wake -parse-as-library -swift-version 6 -warnings-as-errors \
    -target "$(uname -m)-apple-macosx14.0" Sources/StayAwake.swift Tests/StayAwakeTests.swift -o .build/stay-awake-tests
.build/stay-awake-tests

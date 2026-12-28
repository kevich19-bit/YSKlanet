#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
xcrun swiftc -module-cache-path .build/modules -parse-as-library -swift-version 6 -warnings-as-errors \
    -target "$(uname -m)-apple-macosx14.0" Sources/StorageMap.swift Tests/StorageMapTests.swift -o .build/storage-check
.build/storage-check

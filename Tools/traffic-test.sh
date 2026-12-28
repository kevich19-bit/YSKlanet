#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/modules-traffic
options=(-std=c17 -mmacosx-version-min=14.0 -O2 -Wall -Wextra -Werror)
if [[ "${1:-}" = --sanitize ]]; then
    options+=(-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer)
fi
# No live process queries, interface enumeration, AppKit startup or network calls.
verify_fixture_boundaries() {
    local dependencies
    dependencies="$(xcrun nm -u "$1")"
    if grep -E '_(proc_pidinfo|proc_pidfdinfo|getifaddrs|freeifaddrs|socket|connect|NSApplicationMain)$' <<<"$dependencies"; then
        echo "Unexpected live system call in $1" >&2
        exit 1
    fi
}
xcrun clang "${options[@]}" Tests/TrafficAdapterTests.c -o .build/traffic-adapter
verify_fixture_boundaries .build/traffic-adapter
.build/traffic-adapter
xcrun swiftc -module-cache-path .build/modules-traffic -parse-as-library -swift-version 6 -warnings-as-errors \
    -target "$(uname -m)-apple-macosx14.0" Windows/TrafficMonitor.swift Tests/TrafficTests.swift -o .build/traffic-model
verify_fixture_boundaries .build/traffic-model
.build/traffic-model

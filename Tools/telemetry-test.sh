#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
options=(-std=c17 -mmacosx-version-min=14.0 -O2 -Wall -Wextra -Werror)
if [[ "${1:-}" = --sanitize ]]; then
    options+=(-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer)
fi
xcrun clang "${options[@]}" Tests/TelemetryTests.c -framework IOKit -framework CoreFoundation -o .build/telemetry-check
# Never read hardware automatically during builds.
.build/telemetry-check

xcrun clang "${options[@]}" Tests/FanAdapterTests.c -framework IOKit -framework CoreFoundation -o .build/telemetry-protocol
.build/telemetry-protocol

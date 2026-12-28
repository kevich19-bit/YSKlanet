#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
flags=(-O2)
if [[ "${1:-}" == "--sanitize" ]]; then flags=(-g -O1 -fsanitize=address,undefined -fno-omit-frame-pointer -fno-sanitize-recover=all); fi
xcrun clang -mmacosx-version-min=14.0 -std=c17 -Wall -Wextra -Werror -fno-strict-aliasing "${flags[@]}" \
    Tests/MixTests.c -framework CoreAudio -framework AudioToolbox -o .build/mix-test
.build/mix-test

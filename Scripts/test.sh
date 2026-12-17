#!/bin/bash
# The standalone Apple Command Line Tools keep Swift Testing outside the default search paths.
set -euo pipefail
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache"
tools=$(xcode-select -p)
flags=(--disable-sandbox --cache-path .build/cache --config-path .build/config --security-path .build/security --disable-xctest --enable-swift-testing)
if [[ -d "$tools/Library/Developer/Frameworks/Testing.framework" ]]; then
    framework="$tools/Library/Developer/Frameworks"
    flags+=(-Xswiftc "-F$framework" -Xswiftc -plugin-path -Xswiftc "$tools/usr/lib/swift/host/plugins/testing"
            -Xlinker -rpath -Xlinker "$framework"
            -Xlinker -rpath -Xlinker "$tools/Library/Developer/usr/lib")
fi
xcrun swift test "${flags[@]}" "$@"

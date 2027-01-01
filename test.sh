#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
arch="${1:-$(uname -m)}"
target="$arch-apple-macos13.0"
xcrun clang -target "$target" -c Sources/Probe.c -o ".build/test-$arch.o"
xcrun swiftc -O -target "$target" -module-cache-path "$PWD/.build/newcache" -import-objc-header Sources/Probe.h Sources/{AppleMark,MenuIndicator,Monitor,DiskIO,Network,Optimize,Clean,Hardware,Preferences,Series}.swift Tests/Checks.swift Tests/Regression.swift Tests/NetworkRegression.swift ".build/test-$arch.o" -o ".build/checks-$arch"
if [ "${BUILD_ONLY:-0}" != 1 ]; then ".build/checks-$arch"; fi

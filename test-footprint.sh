#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
arch=$(uname -m)
target="$arch-apple-macos13.0"
xcrun clang -target "$target" -c Sources/Probe.c -o .build/footprint.o
xcrun swiftc -O -target "$target" -module-cache-path "$PWD/.build/newcache" -import-objc-header Sources/Probe.h Sources/{AppleMark,MenuIndicator,Monitor,LocalSystem,DiskIO,Network,StorageAttribution,Optimize,Clean,Hardware,Preferences,Series}.swift Tests/Footprint.swift .build/footprint.o -o .build/footprint
.build/footprint

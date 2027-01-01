#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build Screenshots
arch=$(uname -m)
target="$arch-apple-macos13.0"
xcrun clang -target "$target" -c Sources/Probe.c -o .build/render.o
xcrun swiftc -target "$target" -module-cache-path "$PWD/.build/newcache" -import-objc-header Sources/Probe.h Sources/{Theme,AppleMark,MenuIndicator,Monitor,LocalSystem,DiskIO,Network,StorageAttribution,Startup,Diagnosis,DeviceHealth,Optimize,Clean,Hardware,Preferences,Settings,Info,Series,Charts,OptimizeUI,DiskUI,NetworkUI,StorageAttributionUI,StartupUI,DiagnosisUI,DeviceHealthUI,UI}.swift Tests/Render.swift .build/render.o -o .build/render

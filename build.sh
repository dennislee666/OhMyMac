#!/bin/bash
set -eu
cd "$(dirname "$0")"
out=OhMyMac.app/Contents
mkdir -p .build "$out/MacOS" "$out/Resources"
cp Info.plist "$out/"
cp -R Resources/*.lproj "$out/Resources/"
build_slice() {
  local target="$1-apple-macos13.0"
  xcrun clang -target "$target" -O2 -c Sources/Probe.c -o ".build/$1.o"
  xcrun swiftc -target "$target" -module-cache-path "$PWD/.build/newcache" -import-objc-header Sources/Probe.h -O -whole-module-optimization Sources/*.swift ".build/$1.o" -o ".build/$1"
}
build_slice x86_64 &
intel=$!
build_slice arm64
wait "$intel"
xcrun lipo -create .build/arm64 .build/x86_64 -output .build/OhMyMac-universal
mv .build/OhMyMac-universal "$out/MacOS/OhMyMac"
xcrun swiftc -module-cache-path "$PWD/.build/newcache" Sources/AppleMark.swift Icon.swift -o .build/icon-builder
.build/icon-builder
codesign --force --sign - OhMyMac.app
codesign --verify --strict --verbose OhMyMac.app
xcrun lipo -archs "$out/MacOS/OhMyMac"

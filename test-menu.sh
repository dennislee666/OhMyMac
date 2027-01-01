#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .build
target="$(uname -m)-apple-macos13.0"
xcrun clang -target "$target" -c Sources/Probe.c -o .build/menu.o
xcrun swiftc -D MENU_TEST -target "$target" -module-cache-path "$PWD/.build/newcache" -import-objc-header Sources/Probe.h Sources/*.swift Tests/MenuSmoke.swift .build/menu.o -o .build/menu-smoke
if [ "${BUILD_ONLY:-0}" != 1 ]; then .build/menu-smoke; fi

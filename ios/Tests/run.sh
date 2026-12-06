#!/bin/sh
set -eu
cd "$(dirname "$0")"
OUT="$(mktemp -d)"; trap 'rm -rf "$OUT"' EXIT
cp RoutePathCheck.swift "$OUT/main.swift"  # top-level code must live in main.swift
xcrun swiftc -Onone -o "$OUT/check" ../GhostCompanion/RoutePath.swift ../GhostCompanion/DriveProfile.swift "$OUT/main.swift"
"$OUT/check"

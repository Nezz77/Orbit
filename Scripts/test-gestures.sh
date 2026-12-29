#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
for mode in -Onone -O; do
    swiftc "$mode" -whole-module-optimization -swift-version 5 -module-cache-path .build/modules \
        Sources/Vendor/SlideSense/{TouchInput,EdgeGeometry,GestureTypes,SlideEngine}.swift \
        Sources/Gestures/GestureAreas.swift Tests/Gestures/SlideTests.swift -o .build/gesture-tests
    .build/gesture-tests
done

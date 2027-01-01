#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
objects=DerivedData/Build/Intermediates.noindex/Orbit.build/Debug/Orbit.build/Objects-normal/$(uname -m)
if [[ ! -f "$objects/NotchPanelController.o" ]]; then
    echo "Build the Debug scheme with -derivedDataPath DerivedData first." >&2
    exit 1
fi
mkdir -p .build
files=()
for object in "$objects"/*.o; do
    [[ "$object" == */OrbitApp.o ]] || files+=("$object")
done
swiftc -parse-as-library -target "$(uname -m)-apple-macosx26.0" -I DerivedData/Build/Products/Debug \
    -I Vendor/TinyASR Tests/Notch/NotchResizeTests.swift "${files[@]}" Vendor/TinyASR/libtinyasr.a -o .build/notch-tests
mkdir -p .build/notch-test-home
HOME="$PWD/.build/notch-test-home" CFFIXED_USER_HOME="$PWD/.build/notch-test-home" .build/notch-tests

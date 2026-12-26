#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
target=${1:-$(uname -m)}
case "$target" in
    arm64|x86_64) ;;
    *) echo "Choose arm64 or x86_64." >&2; exit 1 ;;
esac
minimum=$(plutil -extract LSMinimumSystemVersion raw ScreenSaver/Saver.plist)
echo "Testing Drift on $target"
mkdir -p .build/fixtures
fixture() {
    ffmpeg -v error -y -f lavfi -i "testsrc2=size=$1:rate=10:duration=1" "${@:3}" ".build/fixtures/$2"
}
fixture 180x320 portrait.mov -c:v libx264
fixture 160x90 test.gif
fixture 160x90 test.png -plays 0 -f apng
fixture 320x180 test.webm -c:v libvpx-vp9
fixture 320x180 test.mkv -c:v libx264
fixture 320x180 test.mp4 -c:v libx264
if command -v gif2webp >/dev/null; then
    gif2webp -quiet .build/fixtures/test.gif -o .build/fixtures/test.webp
elif ffmpeg -hide_banner -encoders 2>/dev/null | grep -q libwebp_anim; then
    fixture 160x90 test.webp -c:v libwebp_anim -loop 0
fi
clang -arch "$target" -mmacosx-version-min="$minimum" -fobjc-arc -framework AppKit -framework ScreenSaver Tests/Drift/BundleHost.m -o ".build/saver-host-$target"
".build/saver-host-$target" "$PWD/DerivedData/Build/Products/Debug/Orbit.app/Contents/Resources/OrbitDrift.saver"
swiftc -module-cache-path .build/modules -swift-version 5 -target "$target-apple-macosx$minimum" -parse-as-library \
    Sources/Drift/Shared/*.swift Sources/Drift/{Desktop,Importer,Model,ScreenSaverSetup}.swift \
    ScreenSaver/*.swift Tests/Drift/Integration.swift -o ".build/integration-$target"
".build/integration-$target"

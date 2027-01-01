#!/bin/bash
# Rebuild the checked-in universal library. Normal Orbit builds only need Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."
revision=388ffb2eb7d3ba39d9c6b39272f2d6a47b1dc454
source_dir="$PWD/.build/tinyasr-$revision"
dest="$PWD/Vendor/TinyASR"

if [[ ! -d "$source_dir/.git" ]]; then
    git init -q "$source_dir"
    git -C "$source_dir" remote add origin https://github.com/dkaraush/tinyasr.git
    git -C "$source_dir" config remote.origin.promisor true
    git -C "$source_dir" config remote.origin.partialclonefilter blob:none
    git -C "$source_dir" sparse-checkout set src include
fi
if [[ ! -f "$source_dir/src/lib.rs" ]]; then
    git -C "$source_dir" fetch --filter=blob:none --depth=1 origin "$revision"
    git -C "$source_dir" checkout --detach "$revision"
fi
cd "$source_dir"
test "$(git rev-parse HEAD)" = "$revision"
git diff --exit-code HEAD -- src include Cargo.toml
# Orbit refreshes live words every four 40 ms frames. Keep the original
# device-dependent backoff, beam search and end-of-sentence processing.
build_dir="$source_dir/orbit-live"
mkdir -p "$build_dir"
cp -R src include Cargo.toml LICENSE "$build_dir/"
cd "$build_dir"
grep -q '^const REFRESH: i64 = 5120;$' src/session.rs
sed -i '' -e 's/const REFRESH: i64 = 5120;/const REFRESH: i64 = 2560; \/\/ Orbit: 160 ms live refresh/' src/session.rs
export CARGO_PROFILE_RELEASE_LTO=fat
export CARGO_PROFILE_RELEASE_STRIP=debuginfo
export MACOSX_DEPLOYMENT_TARGET=26.0
export CARGO_ENCODED_RUSTFLAGS="--remap-path-prefix=$build_dir=/tinyasr"
for arch in aarch64 x86_64; do
    cargo build --offline --release --lib --features c-api --target "$arch-apple-darwin"
done
xcrun lipo -create target/{aarch64,x86_64}-apple-darwin/release/libtinyasr.a -output target/universal.a
ZERO_AR_DATE=1 xcrun strip -S -x -o "$dest/libtinyasr.a" target/universal.a
xcrun lipo -info "$dest/libtinyasr.a"
cp include/tinyasr.h "$dest/"
cp LICENSE "$dest/../../Resources/Licenses/TinyASR.txt"

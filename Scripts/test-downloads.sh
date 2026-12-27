#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'if [[ -n "${server:-}" ]]; then kill "$server"; fi; rm -rf "$tmp"' EXIT
swiftc -swift-version 5 Sources/Workspace/OrbitStorage.swift Sources/Downloads/{DownloadManager,DownloadFiles,VideoDownload}.swift \
  Sources/Vendor/Prism/*.swift Tests/Downloads/*.swift -o "$tmp/test"
ffmpeg -v error -i Resources/Wallpapers/Moonrise.mp4 -c copy -hls_time 1 -hls_playlist_type vod "$tmp/sample.m3u8"
python3 Tests/Downloads/server.py "$tmp" > "$tmp/url" &
server=$!
until [[ -s "$tmp/url" ]]; do kill -0 "$server"; sleep .1; done
"$tmp/test" "$(cat "$tmp/url")" "$tmp"

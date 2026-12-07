#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
sources=Sources/NotchRecorder
swiftc -D DEBUG -module-cache-path "$work/cache" -parse-as-library \
    "$sources/RecordingStore.swift" "$sources/RecordingWaveformView.swift" \
    script/render_icons.swift -o "$work/render"
"$work/render" "$work"
/usr/bin/iconutil -c icns "$work/NotchRecorder.iconset" -o Resources/NotchRecorder.icns
cp "$work/StatusWave.png" Resources/StatusWave.png

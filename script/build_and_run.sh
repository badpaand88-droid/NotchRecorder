#!/usr/bin/env bash
set -euo pipefail

mode="${1:-run}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

app_name=NotchRecorder
bundle_id=app.notchpulse.NotchRecorder
dist="$root/dist"
identity="${NOTCHRECORDER_SIGNING_IDENTITY:--}"
export CLANG_MODULE_CACHE_PATH="$root/.build/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$root/.build/ModuleCache"

case "$mode" in
    --package) ;;
    run|--verify|--logs|--telemetry|--debug|--recording-preview|--build-only)
        build_args=(-c debug)
        ;;
    *) echo "Usage: $0 [--package|--verify|--logs|--telemetry|--debug|--recording-preview|--build-only]" >&2; exit 2 ;;
esac

mkdir -p "$dist"
stage="$(mktemp -d "$dist/.stage.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/$app_name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
if [[ "$mode" == "--package" ]]; then
    architectures=(arm64 x86_64)
    architecture_binaries=()
    for arch in "${architectures[@]}"; do
        # SwiftPM can reuse the same Products/Release path for both triples.
        arch_args=(-c release --scratch-path "$root/.build/package-$arch" --triple "$arch-apple-macosx14.2")
        swift build "${arch_args[@]}"
        architecture_binaries+=("$(swift build "${arch_args[@]}" --show-bin-path)/$app_name")
    done
    /usr/bin/lipo -create "${architecture_binaries[@]}" -output "$app/Contents/MacOS/$app_name"
else
    architectures=("$(uname -m)")
    swift build "${build_args[@]}"
    binary="$(swift build "${build_args[@]}" --show-bin-path)/$app_name"
    install -m 755 "$binary" "$app/Contents/MacOS/$app_name"
fi
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
install -m 644 Resources/NotchRecorder.icns Resources/StatusWave.png "$app/Contents/Resources"

"$root/script/prepare_whisper.sh" "$app/Contents" "${architectures[@]}"

sign_args=(--force --sign "$identity")
if [[ "$identity" != "-" ]]; then
    sign_args+=(--options runtime --timestamp)
fi
/usr/bin/codesign "${sign_args[@]}" --identifier "$bundle_id.whisper" "$app/Contents/Helpers/whisper-cli"
/usr/bin/codesign "${sign_args[@]}" --identifier "$bundle_id" --entitlements Resources/Entitlements.plist "$app"
/usr/bin/codesign --verify --deep --strict "$app"

if [[ "$mode" == "--package" ]]; then
    for executable in "$app/Contents/MacOS/$app_name" "$app/Contents/Helpers/whisper-cli"; do
        slices="$(/usr/bin/lipo -archs "$executable")"
        for arch in "${architectures[@]}"; do
            [[ " $slices " == *" $arch "* ]] || { echo "Missing $arch in $executable" >&2; exit 1; }
        done
    done
    chmod 755 "$stage"
    ln -s /Applications "$stage/Applications"
    image="$dist/$app_name.dmg"
    tmp_image="$dist/.$app_name.$$.dmg"
    trap 'rm -rf "$stage"; rm -f "$tmp_image"' EXIT
    /usr/bin/hdiutil create -quiet -volname "$app_name" -srcfolder "$stage" -format UDZO "$tmp_image"
    if [[ "$identity" != "-" ]]; then
        /usr/bin/codesign --sign "$identity" --timestamp "$tmp_image"
    fi
    /usr/bin/hdiutil verify -quiet "$tmp_image"
    mv -f "$tmp_image" "$image"
    printf 'Installer: %s\n' "$image"
    exit 0
fi

app_bundle="$dist/$app_name.app"
rm -rf "$app_bundle"
mv "$app" "$app_bundle"

[[ "$mode" == "--build-only" ]] && exit 0
# Restart the workspace copy only. An installed copy can be recording.
pkill -TERM -f "^$app_bundle/Contents/MacOS/$app_name($| )" 2>/dev/null || true
case "$mode" in
    run) /usr/bin/open "$app_bundle" ;;
    --recording-preview) /usr/bin/open "$app_bundle" --args --recording-preview ;;
    --verify)
        /usr/bin/open "$app_bundle"
        for attempt in {1..10}; do
            pgrep -f "^$app_bundle/Contents/MacOS/$app_name($| )" && exit 0
            sleep 0.3
        done
        exit 1
        ;;
    --logs|--telemetry)
        /usr/bin/open "$app_bundle"
        /usr/bin/log stream --info --style compact --predicate "subsystem == \"$bundle_id\""
        ;;
    --debug) lldb -- "$app_bundle/Contents/MacOS/$app_name" ;;
esac

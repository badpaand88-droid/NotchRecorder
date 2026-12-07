#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cache="$root/.build/whisper-assets"
version=1.9.6
cmake_version=3.31.6
model=ggml-small-q5_1.bin
mkdir -p "$cache"

download() {
    local url="$1" destination="$2" sha="$3" partial="$2.part"
    if [[ -f "$destination" ]] && printf '%s  %s\n' "$sha" "$destination" | shasum -a 256 -c --status; then
        return
    fi
    curl -fLSs --retry 2 -o "$partial" "$url"
    printf '%s  %s\n' "$sha" "$partial" | shasum -a 256 -c
    mv -f "$partial" "$destination"
}

cmake="$(command -v cmake || true)"
if [[ -z "$cmake" ]]; then
    cmake_dir="$cache/cmake-$cmake_version-macos-universal"
    cmake="$cmake_dir/CMake.app/Contents/bin/cmake"
    if [[ ! -x "$cmake" ]]; then
        cmake_archive="$cache/cmake-$cmake_version-macos-universal.tar.gz"
        download "https://github.com/Kitware/CMake/releases/download/v$cmake_version/${cmake_archive##*/}" \
            "$cmake_archive" 330b9514f5112e5ed4fb08b8b05803b776fd9b539a6ae12927d14dcc0ee2ba8d
        tar -xzf "$cmake_archive" -C "$cache"
    fi
fi

source_dir="$cache/whisper.cpp-$version"
whisper_archive="$cache/whisper-v$version.tar.gz"
if [[ ! -f "$source_dir/CMakeLists.txt" ]]; then
    download "https://codeload.github.com/ggml-org/whisper.cpp/tar.gz/refs/tags/v$version" \
        "$whisper_archive" 7ab15dc88022d2425ad94dcffd8abbf1b6d7018089b4e48d6b40780738e0b445
    tar -xzf "$whisper_archive" -C "$cache"
fi

download "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$model?download=true" \
    "$cache/$model" ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb

contents="$1"
shift
mkdir -p "$contents/Helpers" "$contents/Resources"

binaries=()
for arch in "$@"; do
    build="$cache/build-$version-$arch"
    metal=OFF
    if [[ "$arch" == arm64 ]]; then metal=ON; fi
    "$cmake" -S "$source_dir" -B "$build" \
        -DCMAKE_BUILD_TYPE=Release -DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 -DCMAKE_OSX_ARCHITECTURES="$arch" \
        -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF -DGGML_CCACHE=OFF \
        -DGGML_METAL="$metal" -DGGML_METAL_EMBED_LIBRARY="$metal" \
        -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_EXAMPLES=ON -DWHISPER_BUILD_SERVER=OFF
    "$cmake" --build "$build" --target whisper-cli --parallel 4
    binaries+=("$build/bin/whisper-cli")
done

if [[ "${#binaries[@]}" == 1 ]]; then
    install -m 755 "${binaries[0]}" "$contents/Helpers/whisper-cli"
else
    /usr/bin/lipo -create "${binaries[@]}" -output "$contents/Helpers/whisper-cli"
fi
cp "$cache/$model" "$contents/Resources/$model"
cp "$source_dir/LICENSE" "$contents/Resources/whisper.cpp-LICENSE"

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out="${VINYL_BUILD_DIR:-$PWD/.build}/meter-tests"
mkdir -p "$out"
target="$(uname -m)-apple-macosx14.2"
for module in VinylDSP TubeStage; do
    xcrun clang -target "$target" -std=c11 -Wall -Wextra -Werror -O2 -c "Sources/$module.c" -o "$out/$module.o"
done
objects=("$out/VinylDSP.o" "$out/TubeStage.o")
xcrun clang -target "$target" -std=c11 -O2 -I Sources Tests/MeterTests.c "${objects[@]}" -framework CoreAudio -o "$out/meter"
"$out/meter"
sources=()
for file in Sources/*.swift; do
    [[ "$file" == Sources/VinylToneApp.swift ]] || sources+=("$file")
done
xcrun swiftc -target "$target" -module-cache-path "$out/cache" -import-objc-header Sources/VinylDSP.h \
    "${sources[@]}" Tests/MeterDisplayTests.swift "${objects[@]}" -o "$out/display"
"$out/display"

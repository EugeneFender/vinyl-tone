#!/bin/bash
# Test AVAudioEngine and the real queue with only the final mixer muted.
set -euo pipefail
cd "$(dirname "$0")/.."
./build.sh --app-only
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
sed '/^@main$/d' Sources/VinylToneApp.swift >"$temp/StudioApp.swift"
sed 's/engine.attach(node)/engine.attach(node); engine.mainMixerNode.outputVolume = 0/' Sources/FileAudio.swift >"$temp/MutedAudio.swift"
grep -q 'outputVolume = 0' "$temp/MutedAudio.swift"
sources=()
for file in Sources/*.swift; do
    case "$file" in Sources/VinylToneApp.swift|Sources/Collection.swift|Sources/FileAudio.swift) continue ;; esac
    sources+=("$file")
done
sed 's@static let root = URL.applicationSupportDirectory.*@static let root = URL(fileURLWithPath:"'"$temp"'/Shelf")@' Sources/Collection.swift > "$temp/Collection.swift"
grep -q "$temp/Shelf" "$temp/Collection.swift"
sources+=("$temp/Collection.swift")
arch=$(uname -m)
build="${VINYL_BUILD_DIR:-.build}"
xcrun swiftc -module-cache-path "$build/module-cache" Sources/MusicLibrary.swift Tests/MusicLibraryTest.swift -o "$temp/import"
"$temp/import"
xcrun swiftc -target "$arch-apple-macosx14.2" -module-cache-path "$build/module-cache" \
    -import-objc-header Sources/VinylDSP.h "${sources[@]}" "$temp/StudioApp.swift" "$temp/MutedAudio.swift" \
    Tests/LocalPlayback.swift Tests/ListeningTests.swift "$build/VinylDSP-$arch.o" "$build/TubeStage-$arch.o" -o "$temp/player"
"$temp/player"

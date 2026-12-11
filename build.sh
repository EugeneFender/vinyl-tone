#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")" && pwd)"
build_dir="${VINYL_BUILD_DIR:-$project_dir/.build}"
mkdir -p "$build_dir"
build_dir="$(cd "$build_dir" && pwd)"
app="$build_dir/Vinyl Tone.app"
stage="$build_dir/dmg-stage"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
sources=("$project_dir"/Sources/*.swift)
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$project_dir/Assets/Info.plist" "$app/Contents/Info.plist"

xcrun swift -module-cache-path "$build_dir/module-cache" "$project_dir/Assets/DrawIcon.swift" \
  "$app/Contents/Resources/VinylTone.icns"

for arch in arm64 x86_64; do
    target="$arch-apple-macosx14.2"
    xcrun clang -target "$target" -isysroot "$sdk" -std=c11 -O3 -Wall -Wextra -Werror \
      -c "$project_dir/Sources/VinylDSP.c" -o "$build_dir/dsp-$arch.o"
    xcrun swiftc -target "$target" -sdk "$sdk" -module-cache-path "$build_dir/module-cache" \
      -O -whole-module-optimization -import-objc-header "$project_dir/Sources/VinylDSP.h" \
      "${sources[@]}" "$build_dir/dsp-$arch.o" -o "$build_dir/VinylTone-$arch"
done
xcrun lipo -create "$build_dir/VinylTone-arm64" "$build_dir/VinylTone-x86_64" -output "$app/Contents/MacOS/VinylTone"
signer="${VINYL_SIGN_IDENTITY:--}"
if [[ "$signer" == "-" ]]; then
    codesign --force --entitlements "$project_dir/Assets/Entitlements.plist" --sign - "$app"
else
    codesign --force --options runtime --timestamp --entitlements "$project_dir/Assets/Entitlements.plist" --sign "$signer" "$app"
fi
codesign --verify --strict "$app"

if [[ "${1:-}" == "--app-only" ]]; then
    printf '%s\n' "$app"
    exit
fi

mkdir -p "$stage"
ditto "$app" "$stage/Vinyl Tone.app"
ln -sfn /Applications "$stage/Applications"
dmg="${VINYL_DMG_PATH:-$build_dir/Vinyl Tone.dmg}"
hdiutil create -ov -volname 'Vinyl Tone' -srcfolder "$stage" -fs HFS+ -format UDZO "$dmg"
hdiutil verify "$dmg"
printf '%s\n' "$dmg"

#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")" && pwd)"
build_dir="${VINYL_BUILD_DIR:-$project_dir/.build}"
mkdir -p "$build_dir"
build_dir="$(cd "$build_dir" && pwd)"
app="$build_dir/Vinyl Tone.app"
adapter="$project_dir/Vendor/MediaRemoteAdapter"
framework="$app/Contents/Frameworks/MediaRemoteAdapter.framework"
framework_version="$framework/Versions/A"
stage="$build_dir/dmg-stage"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
sources=("$project_dir"/Sources/*.swift)
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$framework_version/Resources"
ln -sfn A "$framework/Versions/Current"
ln -sfn Versions/Current/MediaRemoteAdapter "$framework/MediaRemoteAdapter"
ln -sfn Versions/Current/Resources "$framework/Resources"
cp "$project_dir/LICENSE" "$app/Contents/Resources/LICENSE"
cp "$adapter/bin/mediaremote-adapter.pl" "$app/Contents/Resources/"
cp "$adapter/LICENSE" "$framework_version/Resources/LICENSE"
cat > "$framework_version/Resources/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleIdentifier</key><string>app.vinyltone.MediaRemoteAdapter</string>
    <key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
    <key>CFBundlePackageType</key><string>FMWK</string>
    <key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST

xcrun clang -isysroot "$sdk" -arch arm64 -arch x86_64 -mmacosx-version-min=14.2 \
  -O2 -dynamiclib -fobjc-arc -I "$adapter/include" -I "$adapter/src" \
  "$adapter"/src/adapter/*.m "$adapter"/src/private/*.m "$adapter"/src/utility/*.m \
  -framework AppKit -framework Foundation -framework UniformTypeIdentifiers \
  -install_name '@rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter' \
  -o "$framework_version/MediaRemoteAdapter"
cp "$project_dir/Assets/Info.plist" "$app/Contents/Info.plist"
for graphics in Materials Chassis; do
    /usr/bin/ditto "$project_dir/Assets/$graphics" "$app/Contents/Resources/$graphics"
done
for localization in "$project_dir"/Assets/Localizations/*.lproj; do
    /usr/bin/ditto "$localization" "$app/Contents/Resources/${localization##*/}"
done

xcrun swift -module-cache-path "$build_dir/module-cache" "$project_dir/Assets/DrawIcon.swift" \
  "$app/Contents/Resources/VinylTone.icns"

for arch in arm64 x86_64; do
    target="$arch-apple-macosx14.2"
    dsp_objects=()
    for module in VinylDSP TubeStage; do
        object="$build_dir/$module-$arch.o"
        xcrun clang -target "$target" -isysroot "$sdk" -std=c11 -O3 -Wall -Wextra -Werror \
          -c "$project_dir/Sources/$module.c" -o "$object"
        dsp_objects+=("$object")
    done
    xcrun swiftc -target "$target" -sdk "$sdk" -module-cache-path "$build_dir/module-cache" \
      -O -whole-module-optimization -import-objc-header "$project_dir/Sources/VinylDSP.h" \
      "${sources[@]}" "${dsp_objects[@]}" -o "$build_dir/VinylTone-$arch"
done
xcrun lipo -create "$build_dir/VinylTone-arm64" "$build_dir/VinylTone-x86_64" -output "$app/Contents/MacOS/VinylTone"
signer="${VINYL_SIGN_IDENTITY:--}"
if [[ "$signer" == "-" ]]; then
    codesign --force --sign - "$framework"
    codesign --force --sign - "$app"
else
    codesign --force --timestamp --sign "$signer" "$framework"
    codesign --force --options runtime --timestamp --sign "$signer" "$app"
fi
codesign --verify --deep --strict "$app"

if [[ "${1:-}" == "--app-only" ]]; then
    printf '%s\n' "$app"
    exit
fi

mkdir -p "$stage"
ditto "$app" "$stage/Vinyl Tone.app"
cp "$project_dir/LICENSE" "$stage/LICENSE.txt"
cp "$adapter/LICENSE" "$stage/MediaRemoteAdapter-LICENSE.txt"
ln -sfn /Applications "$stage/Applications"
dmg="${VINYL_DMG_PATH:-$build_dir/Vinyl Tone.dmg}"
hdiutil create -ov -volname 'Vinyl Tone' -srcfolder "$stage" -fs HFS+ -format UDZO "$dmg"
hdiutil verify "$dmg"
printf '%s\n' "$dmg"

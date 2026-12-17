#!/usr/bin/env bash
# Build from a clean checkout, keeping the release key outside Gradle and CI.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ -z "$(git status --porcelain)" ]] || { echo 'Commit or stash changes first.' >&2; exit 1; }
: "${ANDROID_HOME:?Set ANDROID_HOME to the Android SDK}"
tools="$ANDROID_HOME/build-tools/36.0.0"
keys="$HOME/.android/vinyl-tone"
version=$(awk -F'"' '/^ *versionName / {print $2}' android/app/build.gradle)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
out="$PWD/.build/android-$version"
mkdir -p "$out"
unset VINYL_JNI_DIR
(cd android && ./gradlew --no-daemon :app:clean :app:assembleRelease)
src=android/app/build/outputs/apk/release/app-release-unsigned.apk
info=$("$tools/aapt" dump badging "$src")
grep -F "package: name='app.vinyltone.lab'" <<< "$info" | grep -F "versionName='$version'"
grep -F "native-code: 'arm64-v8a' 'x86_64'" <<< "$info"
if grep -q 'application-debuggable' <<< "$info"; then exit 1; fi
"$tools/zipalign" -c -P 16 4 "$src"
name="VinylTone-Android-$version"
"$tools/apksigner" sign --ks "$keys/release.p12" --ks-key-alias vinyl-tone \
  --ks-pass "file:$keys/release.pass" --v4-signing-enabled false --out "$out/$name.apk" "$src"
cert=$("$tools/apksigner" verify --print-certs "$out/$name.apk")
grep -Fx 'Signer #1 certificate SHA-256 digest: faa9d7dbb7de5f5a8acfe5241e07b98a70299d9a7a3abcdc60aa32c663bbc965' <<< "$cert"
git archive --format=zip --prefix="$name/" -o "$out/$name.zip" HEAD
(cd "$out" && shasum -a 256 "$name.apk" "$name.zip" > SHA256SUMS)
echo "$out"

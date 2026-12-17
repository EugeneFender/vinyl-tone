#!/bin/bash
set -euo pipefail
# Run inside the bookworm build container after CMake and the audio checks.
cd "$(dirname "$0")"
build=$(realpath "${1:-/build}")
test "$(dpkg --print-architecture)" = amd64
version=$(sed -n 's/^CMAKE_PROJECT_VERSION:STATIC=//p' "$build/bin/CMakeCache.txt")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
stage=$(mktemp -d)
root="$stage/root"
dist="$build/dist"
mkdir -p "$dist"
DESTDIR="$root" cmake --install "$build/bin" --prefix /usr --strip
mkdir -p "$root/DEBIAN"
cat > "$root/DEBIAN/control" <<CONTROL
Package: vinyl-tone
Version: $version
Section: sound
Priority: optional
Architecture: amd64
Maintainer: Eugene Fender <EugeneFender@users.noreply.github.com>
Homepage: https://github.com/EugeneFender/vinyl-tone
Depends: python3, ca-certificates, libcairo2, libgdk-pixbuf-2.0-0, libglib2.0-0, libc6 (>= 2.36), libstdc++6 (>= 12), libgtk-3-0 (>= 3.24) | libqt6widgets6 (>= 6.4), libgtk-3-0 (>= 3.24) | libqt6dbus6 (>= 6.4), libgtk-3-0 (>= 3.24) | qt6-qpa-plugins, libpipewire-0.3-0 (>= 0.3.65), pipewire-pulse, pulseaudio-utils
Recommends: wireplumber, curl
Suggests: qt6-wayland
Description: Real-time vinyl effects for PipeWire
 Stereo virtual output with parametric EQ and tube amplification.
CONTROL
deb="vinyl-tone_${version}_amd64.deb"
rpm="vinyl-tone-$version-1.x86_64.rpm"
image="VinylTone-$version-x86_64.AppImage"
dpkg-deb --root-owner-group -Zxz --build "$root" "$dist/$deb"
rpmbuild -bb --define "_topdir $stage/rpm" --define "vt_root $root" \
  --define "vt_version $version" --define "_buildhost linux" vinyl-tone.spec
cp "$stage/rpm/RPMS/x86_64/$rpm" "$dist/"
app="$stage/AppDir"
mkdir -p "$app/usr/lib" "$app/usr/plugins/platforms" "$app/usr/plugins/imageformats"
cp -a "$root/usr" "$app/"
cp AppRun "$app/"
cp "$root/usr/share/applications/vinyl-tone.desktop" "$app/"
cp "$root/usr/share/icons/hicolor/64x64/apps/vinyl-tone.png" "$app/"
ln -s vinyl-tone.png "$app/.DirIcon"
plugins=/usr/lib/x86_64-linux-gnu/qt6/plugins
cp "$plugins/platforms/libqxcb.so" "$app/usr/plugins/platforms/"
cp "$plugins/imageformats/libqjpeg.so" "$app/usr/plugins/imageformats/"
mkdir "$app/usr/fallback"
ln "$app/usr/bin/vinyl-tone-qt" "$app/usr/fallback/vinyl-tone-qt"
cp fallback "$app/usr/fallback/run"
printf '[Paths]\nPrefix=..\nPlugins=plugins\n' > "$app/usr/fallback/qt.conf"
# Keep host graphics drivers, PipeWire and its SPA plugins on the same system ABI.
for file in $(ldd "$app/usr/bin/vinyl-tone-qt" "$app"/usr/plugins/*/*.so | awk '/=> \// {print $3}' | sort -u); do
  case "$(basename "$file")" in
    libQt6*|libicu*|libdouble-conversion*|libmd4c*|libb2.*|libpcre2-16*|libxcb-*|libxkbcommon-x11*|libjpeg.*)
      cp -L "$file" "$app/usr/lib/"
      package=$(dpkg-query -S "$(realpath "$file")" | head -1 | cut -d: -f1)
      mkdir -p "$app/usr/share/doc/$package"
      cp -L "/usr/share/doc/$package/copyright" "$app/usr/share/doc/$package/"
    ;;
  esac
done
cp /usr/share/common-licenses/{LGPL-3,GPL-3} "$app/usr/share/doc/"
runtime="$build/runtime-x86_64"
echo "617aa77314d57c8b8e4fae9c3f0b35af7b30d5529cb69e98f64f92510ed98a46  $runtime" | sha256sum -c -
mksquashfs "$app" "$stage/app.squashfs" -noappend -no-xattrs -all-root -comp zstd -Xcompression-level 17 -processors 3 -no-progress
cat "$runtime" "$stage/app.squashfs" > "$dist/$image"
chmod +x "$dist/$image"
cd "$dist"
sha256sum "$deb" "$rpm" "$image" > SHA256SUMS
sha256sum -c SHA256SUMS

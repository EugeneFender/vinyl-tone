#!/bin/bash
# Run inside the disposable packaging container with Xvfb and both runtimes.
set -euo pipefail
export XDG_RUNTIME_DIR=$(mktemp -d) DISPLAY=:16
export XDG_CONFIG_HOME="$XDG_RUNTIME_DIR/config"
cd "$XDG_RUNTIME_DIR"
Xvfb "$DISPLAY" -screen 0 1440x960x24 >x.log 2>&1 &
sleep 1
dpkg -i /build/dist/*.deb
for pair in KDE:qt GNOME:gtk XFCE:gtk LXQt:qt X-Cinnamon:gtk MATE:gtk; do
    result=$(XDG_CURRENT_DESKTOP=${pair%:*} vinyl-tone --print-ui)
    echo "$pair -> $result"
    test "$result" = "${pair#*:}"
done
test "$(VINYL_UI=qt XDG_CURRENT_DESKTOP=GNOME vinyl-tone --print-ui)" = qt
test "$(VINYL_UI=gtk XDG_CURRENT_DESKTOP=KDE vinyl-tone --print-ui)" = gtk
mkdir -p "$XDG_CONFIG_HOME/VinylTone"
file="$XDG_CONFIG_HOME/VinylTone/vinyl-tone.conf"
printf '[General]\nlanguage=ru\ncolor=48\npower=false\nskin=4\npressing=15\nband2=0 1250 3.5 1.3 1\n' > "$file"
for ui in gtk qt gtk; do
    VINYL_UI=$ui vinyl-tone --check-ui
    cp window.png "/build/$ui.png"
    for item in language=ru color=48 power=false skin=4 pressing=15 'band2=0 1250 3.5 1.3 1'; do
        grep -Fx "$item" "$file"
    done
done
for ui in gtk qt; do
    VINYL_UI=$ui dbus-run-session -- /build/bin/test-player "$ui"
    if cmp -s "$ui-paused.png" "$ui-playing.png"; then
        echo "Playback state did not change the $ui window"
        exit 1
    fi
    cp "$ui-paused.png" "$ui-playing.png" /build/
    VT_CHECK_ROOM=1 VINYL_UI=$ui vinyl-tone --check-ui
    cp window.png "/build/$ui-room.png"
    test "$(stat -c %s window.png)" -gt 50000
done
rpm -K /build/dist/*.rpm
rpm -i --root "$PWD/rpm" --nodeps /build/dist/*.rpm
for ui in gtk qt; do VINYL_UI=$ui rpm/usr/bin/vinyl-tone --check-ui; done
unsquashfs -no-xattrs -processors 2 -no-progress -o "$(stat -c %s /build/runtime-x86_64)" /build/dist/*.AppImage
cd squashfs-root
for ui in gtk qt; do VINYL_UI=$ui ./AppRun --check-ui; done
mv usr/bin/vinyl-tone-qt ../qt
test "$(XDG_CURRENT_DESKTOP=KDE ./AppRun --print-ui)" = gtk
mv usr/bin/vinyl-tone-gtk ../gtk
test "$(./AppRun --print-ui)" = qt-bundled
./AppRun --check-ui
echo "UI checks passed"

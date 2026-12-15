#!/bin/bash
# Exercise the bundled runtime, including its own decompressor, without FUSE.
set -euo pipefail
runner=()
if [ -n "${VT_EMULATOR:-}" ]; then runner=("$VT_EMULATOR"); fi
export XDG_RUNTIME_DIR=$(mktemp -d)
export XDG_CONFIG_HOME="$XDG_RUNTIME_DIR/config"
cd "$XDG_RUNTIME_DIR"
for ui in gtk qt; do
    VINYL_UI=$ui xvfb-run -a "${runner[@]}" /build/dist/*.AppImage --appimage-extract-and-run --check-ui
    test -s window.png
    mv window.png "$ui.png"
    echo "$ui runtime OK"
done

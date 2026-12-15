#!/bin/bash
# Use only inside a disposable test container. Never touch the desktop session.
set -euo pipefail
if [[ ! -v VT_TEST_SESSION ]]; then
  export VT_TEST_SESSION=1 XDG_RUNTIME_DIR=$(mktemp -d)
  unset PIPEWIRE_REMOTE PULSE_SERVER PULSE_RUNTIME_PATH
  exec dbus-run-session -- "$0" "$(realpath "$1")"
fi
cd "$XDG_RUNTIME_DIR"
export DBUS_SYSTEM_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS"
export XDG_CONFIG_HOME="$PWD/settings"
mkdir -p "$XDG_CONFIG_HOME/wireplumber/bluetooth.lua.d"
echo 'bluez_monitor.properties["with-logind"] = false' > "$XDG_CONFIG_HOME/wireplumber/bluetooth.lua.d/99-container.lua"
pipewire >server.log 2>&1 & server=$!
wireplumber >session.log 2>&1 & manager=$!
pipewire-pulse >pulse.log 2>&1 & pulse=$!
cleanup() {
  if [[ $? != 0 ]]; then
    pactl list short sinks || true
    pw-link -l || true
    tail -n 20 *.log || true
  fi
  kill "$pulse" "$manager" "$server" 2>/dev/null || true
}
trap cleanup EXIT
waitsink() {
  for i in {1..80}; do
    if pactl list short sinks 2>/dev/null | grep -w "$1"; then return; fi
    sleep .2
  done
  return 1
}
for i in {1..50}; do pactl info >/dev/null 2>&1 && break; sleep .2; done
pactl load-module module-null-sink sink_name=vt_test rate=48000 channels=2
waitsink vt_test
for i in {1..15}; do pactl set-default-sink vt_test && break; sleep .25; done
if [[ -n "${VT_UI_CHECK:-}" ]]; then
  mkdir -p "$XDG_CONFIG_HOME/VinylTone"
  printf '[General]\nlanguage=ru\n' > "$XDG_CONFIG_HOME/VinylTone/vinyl-tone.conf"
  for ui in gtk qt; do
    VINYL_UI="$ui" xvfb-run -a vinyl-tone --check-ui
    cp window.png "$VT_UI_CHECK/$ui-live.png"
  done
fi
python3 - <<'PYWAV'
import math, struct, wave
with wave.open('queue.wav','wb') as f:
    f.setparams((1,2,44100,0,'NONE',''))
    f.writeframes(b''.join(struct.pack('<h',int(2000*math.sin(i*.06))) for i in range(66150)))
PYWAV
"$1/test-music" "$PWD/queue.wav"
"$1/test-route" vt_test >route.log 2>&1 & testpid=$!
waitsink vinyl-tone
test "$(pactl get-default-sink)" = vt_test
python3 - <<'PY'
import math,struct
with open('tone','wb') as f:
    for i in range(48000*3):
        f.write(struct.pack('<ff',.22*math.sin(2*math.pi*440*i/48000),.19*math.sin(2*math.pi*12000*i/48000)))
PY
for mode in dry wet; do
  touch "$mode"
  parec --device=vt_test.monitor --raw --rate=48000 --format=float32le --channels=2 --latency-msec=50 > "$mode.raw" & monitor=$!
  sleep .4
  timeout 15 pacat --device=vinyl-tone --raw --rate=48000 --format=float32le --channels=2 < tone
  sleep .4
  kill "$monitor" || true
  wait "$monitor" || true
done
touch finish
wait "$testpid"
! pactl list short sinks | grep -w vinyl-tone
python3 - <<'PY'
import array,math
def levels(name):
    samples=array.array('f')
    samples.frombytes(open(name+'.raw','rb').read())
    assert samples and all(math.isfinite(x) and abs(x)<=1 for x in samples)
    # Maximum full-window RMS avoids dependence on initial silence and scheduler timing.
    return [max(math.sqrt(sum(x*x for x in samples[i+c:i+9600:2])/4800)
                for i in range(0,len(samples)-9600,9600)) for c in [0,1]]
dry,wet=levels('dry'),levels('wet')
print("Monitor RMS, dry",dry,"wet",wet)
assert .14<dry[0]<.17 and .12<dry[1]<.15
assert wet[0]>.025 and wet[1]<dry[1]*.65
PY

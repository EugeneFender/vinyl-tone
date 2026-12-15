#!/bin/bash
# Use only inside a disposable test container. Never touch the desktop session.
set -euo pipefail
if [[ -z "${VT_TEST_SESSION:-}" ]]; then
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
check_target() {
  for i in {1..40}; do
    if pactl list short sink-inputs | awk -v id="$1" -v sink="$2" '$1==id && $2==sink {ok=1} END{exit !ok}'; then return; fi
    sleep .15
  done
  pactl list short sink-inputs
  return 1
}
if [[ -n "${VT_INSTALLED:-}" ]]; then
  mkdir -p "$XDG_CONFIG_HOME/VinylTone"
  printf '[General]\nlanguage=ru\npower=true\n' > "$XDG_CONFIG_HOME/VinylTone/vinyl-tone.conf"
  pacat --client-name=MusicBox </dev/zero & player=$!
  sleep .8
  music=$(pactl list short sink-inputs | tail -1 | cut -f1)
  VINYL_UI="$VT_INSTALLED" vinyl-tone >player.log 2>&1 & gui=$!
  waitsink vinyl-tone
  target=$(pactl list short sinks | awk '$2=="vinyl-tone"{print $1}')
  check_target "$music" "$target"
  echo "Installed $VT_INSTALLED automatically connected MusicBox"
  kill "$gui" "$player"
  exit 0
fi
if [[ -n "${VT_UI_CHECK:-}" ]]; then
  mkdir -p "$XDG_CONFIG_HOME/VinylTone"
  printf '[General]\nlanguage=ru\npower=true\n' > "$XDG_CONFIG_HOME/VinylTone/vinyl-tone.conf"
  for ui in gtk qt; do
    VINYL_UI="$ui" xvfb-run -a vinyl-tone --check-ui
    cp window.png "$VT_UI_CHECK/$ui-live.png"
  done
fi
if [[ -n "${VT_RATE:-}" ]]; then
  pw-metadata -n settings 0 clock.force-rate "$VT_RATE"
  pw-metadata -n settings 0 clock.force-quantum "${VT_QUANTUM:-1024}"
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
if [[ -n "${VT_CAPTURE:-}" ]]; then cp dry.raw "$VT_CAPTURE"; fi
grep -q 'state=2' route.log
physical=$(pactl list short sinks | awk '$2=="vt_test"{print $1}')
virtual=$(pactl list short sinks | awk '$2=="vinyl-tone"{print $1}')
pacat --client-name=MusicBox </dev/zero & first=$!
sleep .6
music=$(pactl list short sink-inputs | tail -1 | cut -f1)
touch single
check_target "$music" "$virtual"
pacat --client-name=Other </dev/zero & second=$!
sleep .6
other=$(pactl list short sink-inputs | tail -1 | cut -f1)
check_target "$other" "$physical"
touch auto
check_target "$other" "$virtual"
mv auto disabled
mv single none
check_target "$music" "$physical"
check_target "$other" "$physical"
touch auto
check_target "$music" "$virtual"
touch finish
wait "$testpid"
check_target "$music" "$physical"
check_target "$other" "$physical"
test "$(pactl get-default-sink)" = vt_test
kill "$first" "$second"
echo "Automatic routing and restore passed"
! pactl list short sinks | grep -w vinyl-tone
python3 - <<'PY'
import array,math
def levels(name):
    samples=array.array('f')
    samples.frombytes(open(name+'.raw','rb').read())
    assert samples and all(math.isfinite(x) and abs(x)<=1 for x in samples)
    # A 440 Hz sine reaches a peak in every 2.5 ms block. Ignore only
    # leading/trailing silence and a few frames of resampler ringing.
    left=samples[::2]
    active=[i for i in range(0,len(left)-120,120) if max(map(abs,left[i:i+120]))>.05]
    span=active[-1]-active[0]+120
    gap=max(b-a-120 for a,b in zip(active,active[1:]))
    print(name,"tone span",span,"frames, longest internal silence",gap,"frames")
    assert gap==0
    # Allow the deliberate delay and decay of the vinyl processor.
    assert abs(span-144000)<=(240 if name=='dry' else 4800)
    # Maximum full-window RMS avoids dependence on initial silence and scheduler timing.
    return [max(math.sqrt(sum(x*x for x in samples[i+c:i+9600:2])/4800)
                for i in range(0,len(samples)-9600,9600)) for c in [0,1]]
dry,wet=levels('dry'),levels('wet')
print("Monitor RMS, dry",dry,"wet",wet)
assert .14<dry[0]<.17 and .12<dry[1]<.15
assert wet[0]>.025 and wet[1]<dry[1]*.65
PY

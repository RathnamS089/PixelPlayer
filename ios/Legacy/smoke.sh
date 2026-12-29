#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -eu
cd "$(dirname "$0")"
D=${1:?Provide the UUID of a booted simulator}
B=${PIXELPLAYER_SMOKE_BUNDLE:-org.pixelplayer.legacy.smoke}
make SDK=iphonesimulator
app=build/Smoke.app
ditto build/iphonesimulator/PixelPlayer.app "$app"
plutil -replace CFBundleIdentifier -string "$B" "$app/Info.plist"
codesign --force -s - "$app"
xcrun simctl install "$D" "$app"
data=$(xcrun simctl get_app_container "$D" "$B" data)
python3 - "$data/Documents" <<'PY'
import sys, wave, pathlib
p=pathlib.Path(sys.argv[1])
if list(p.iterdir()):
    raise SystemExit("Test container must be empty. Remove the previous smoke app first.")
for title in ['01 Silent test','02 Silent test']:
    with wave.open(str(p/(title+'.wav')),'wb') as f:
        f.setparams((1,2,22050,0,'NONE','NONE'))
        f.writeframes(bytes(22050*2*30))
PY
log="$PWD/build/smoke.log"
: > "$log"
xcrun simctl launch --stderr="$log" "$D" "$B" -LegacySmokeTest
for i in {1..30}; do
    if grep -q 'Legacy smoke test passed' "$log"; then
        sleep 1
        xcrun simctl io "$D" screenshot build/legacy.png
        echo "Legacy smoke test passed"
        exit 0
    fi
    sleep 1
done
cat "$log"
exit 1

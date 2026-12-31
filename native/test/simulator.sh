#!/bin/bash
# Runs a 155-second workout in the iPhone simulator while PaceUp is in the background, then checks
# that the cues came at the right times, GPS kept recording, and the run was saved.
set -euo pipefail
APP=$1; ID=com.mattburleson.paceup; OUT=${2:-/tmp/paceup-test}; mkdir -p "$OUT"
DEV=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
print(next(x["udid"] for k in sorted((k for k in d if "iOS" in k), key=lambda k:[int(n) for n in k.split("iOS-")[1].split("-")], reverse=True) for x in d[k] if x["name"].startswith("iPhone")))')
xcrun simctl boot "$DEV" || true
xcrun simctl bootstatus "$DEV" -b >/dev/null
xcrun simctl install "$DEV" "$APP"
xcrun simctl privacy "$DEV" grant location "$ID"
# Settings is slow to open the first time, so open it once before the workout starts
xcrun simctl launch "$DEV" com.apple.Preferences; sleep 45
# 2.8 m/s, updated every second, along a bent path long enough (25 minutes) to outlast a slow simulator
xcrun simctl location "$DEV" start --speed=2.8 --interval=1 35.46760,-97.51640 35.46900,-97.51640 35.46900,-97.51300 35.50500,-97.51300
xcrun simctl launch "$DEV" "$ID"
DATA=$(xcrun simctl get_app_container "$DEV" "$ID" data)
for _ in $(seq 1 90); do grep -q start "$DATA/Documents/workout-log.txt" 2>/dev/null && break; sleep 1; done
sleep 4; xcrun simctl io "$DEV" screenshot "$OUT/1-start.png" >/dev/null
xcrun simctl launch "$DEV" com.apple.Preferences   # PaceUp goes to the background
sleep 156
xcrun simctl launch "$DEV" "$ID"                    # and comes back after the workout ended
sleep 4; xcrun simctl io "$DEV" screenshot "$OUT/2-finish.png" >/dev/null
sleep 16; xcrun simctl io "$DEV" screenshot "$OUT/3-home.png" >/dev/null
cp "$DATA/Documents/workout-log.txt" "$DATA/Library/Application Support/PaceUp/"*.json "$OUT/" || true
echo "--- log"; cat "$OUT/workout-log.txt"; echo "--- run"; cat "$OUT/prog.json"; echo
xcrun simctl shutdown "$DEV" || true
RESULT=0
python3 - "$OUT" <<'P' || RESULT=1
import json,re,sys
o=sys.argv[1]; log=[l.split(' ',2) for l in open(o+'/workout-log.txt').read().splitlines()]; bad=0
def ck(n,ok,x=''):
    global bad; bad+=not ok; print('PASS' if ok else 'FAIL',n,x,flush=True)
t0=int(log[0][0]); cues=[(round((int(t)-t0)/1000,1),state,re.match(r'cue (\S*) late=(-?\d+)ms',m)) for t,state,m in log if m.startswith('cue')]
want=[(75,'chime-run+run'),(78,'half'),(100,'chime-walk+walk'),(120,'chime-run+run'),(140,'chime-walk+cool'),(155,'done')]
ck('every cue, in order',[c[2][1] for c in cues]==[w[1] for w in want],[c[2][1] for c in cues])
ck('on time',all(abs(c[0]-w[0])<1 for c,w in zip(cues,want)),[c[0] for c in cues])
ck('while in the background',all(c[1]=='background' for c in cues),{c[1] for c in cues})
stop=[l for l in log if l[2].startswith('stop')]; ck('GPS stops itself after the end',len(stop)==1 and stop[0][1]=='background',stop)
h=json.load(open(o+'/prog.json'))['history']; ck('run saved',len(h)==1 and h[0]['totSec']==155 and h[0]['runSec']==45,h)
ck('miles recorded in the background',.23<h[0]['miles']<.31,h[0]['miles']); ck('real finish time',abs(h[0]['ts']-t0-155000)<1500,h[0]['ts']-t0)
r=json.load(open(o+'/routes.json')); segs=[s[0] for s in list(r.values())[0]]; ck('route colors',segs==list('wrwrw'),segs)
sys.exit(bool(bad))
P
# Small copies in the log, so the screens can be checked without downloading anything
for f in 1-start 2-finish 3-home; do
  sips -Z 900 -s format jpeg -s formatOptions 55 "$OUT/$f.png" --out "$OUT/$f.jpg" >/dev/null
  base64 < "$OUT/$f.jpg" | tr -d '\n' | fold -w 3000 | sed "s/^/IMAGE $f /"; echo
done
exit $RESULT

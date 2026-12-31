# PaceUp for iPhone

The same `index.html` as the website, wrapped with Capacitor, plus one small plugin.

- `plugins/paceup-workout`: GPS, cue timing, sounds and vibration, in Swift. These keep going when the phone is locked.
- `sounds`: the cue recordings. The voice is made with the public-domain LJ Speech voice.
- `scripts/www.mjs`: copies the web app into `www/`.
- `test/screens.py`: checks the page's iPhone behavior on a computer.
- `test/simulator.sh`: runs a workout in the iPhone simulator with the app in the background.

GitHub Actions ("iPhone app") builds and tests every change. Pushing a tag named `testflight-1` (then 2, 3...) sends a build to TestFlight; the secrets it needs are listed at the top of `.github/workflows/iphone.yml`.

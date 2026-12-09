#!/bin/bash
# On a GitHub macOS runner: install the app the way the README says, give it a
# screen link, and check that the menu bar shows that screen's times.
# Never echo the link or anything built from it: it is the screen's password.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/screenshots

# The times a person in Sweden sees.
sudo systemsetup -settimezone Europe/Stockholm >/dev/null 2>&1 || sudo ln -sf /usr/share/zoneinfo/Europe/Stockholm /etc/localtime

if [ -z "${ALREADY_INSTALLED:-}" ]; then
  echo "== install with install.sh, from the zip just built"
  NEXTNAMAZ_ZIP="file://$PWD/build/NextNamaz.zip" NEXTNAMAZ_NO_OPEN=1 bash install.sh
fi
APP=/Applications/NextNamaz.app
codesign --verify --strict "$APP"
echo "architectures: $(lipo -archs "$APP/Contents/MacOS/NextNamaz")"

if [ -n "${TEST_SCREEN_LINK:-}" ]; then
  echo "== screen: the repo's test screen on nextnamaz.com"
  LINK="$TEST_SCREEN_LINK"
else
  echo "== screen: a stand-in server (no TEST_SCREEN_LINK secret here)"
  python3 scripts/stub-server.py &
  # Wait until it answers: python can take a few seconds to start on a busy runner.
  for _ in $(seq 1 30); do curl -fsS -o /dev/null http://127.0.0.1:3100/api/screens/00000000-0000-4000-8000-000000000000/times && break; sleep 1; done
  LINK="http://127.0.0.1:3100/tv/00000000-0000-4000-8000-000000000000"
fi
ID="$(printf '%s' "$LINK" | grep -oE '[0-9a-f-]{36}' | tail -1)"
ORIGIN="$(printf '%s' "$LINK" | grep -oE '^https?://[^/]+')"
EXPECTED="$(curl -fsS "$ORIGIN/api/screens/$ID/times" | python3 -c 'import json,sys; t=json.load(sys.stdin)["times"]; print(" ".join(f"{k} {t[k]}" for k in ["fajr","sunrise","dhuhr","asr","maghrib","isha"]))')"
echo "the screen's times: $EXPECTED"

defaults write com.nextnamaz.menubar screenLink "$LINK"
# No login item on a CI machine.
defaults write com.nextnamaz.menubar loginItemOffered -bool true

echo "== open the app"
open "$APP"
for _ in $(seq 1 30); do
  log show --last 5m --predicate 'subsystem == "com.nextnamaz.menubar"' --style compact > build/app.log 2>/dev/null || true
  grep -q 'label:' build/app.log && break
  sleep 2
done
grep -E 'times:|label:|notifications|not found|could not|answered' build/app.log || true

pgrep -x NextNamaz >/dev/null || { echo "FAIL: the app is not running"; exit 1; }
grep -q "times: $EXPECTED" build/app.log || { echo "FAIL: the app's times differ from the screen's"; exit 1; }
LABEL="$(grep -oE 'label: .*' build/app.log | tail -1 | cut -d' ' -f2-)"
echo "menu bar: $LABEL"
[[ "$LABEL" =~ ^(Fajr|Sunrise|Dhuhr|Asr|Maghrib|Isha)\ in\ [0-9]{2}:[0-9]{2}$ ]] || { echo "FAIL: unexpected menu bar text"; exit 1; }

echo "== screenshots"
sleep 2
screencapture -x build/screenshots/screen.png
# Opening the menu needs Accessibility for osascript; the runner may not grant it.
if osascript -e 'tell application "System Events" to tell process "NextNamaz" to click menu bar item 1 of menu bar 2' >/dev/null 2>&1; then
  sleep 1.5
  screencapture -x build/screenshots/menu-open.png
  osascript -e 'tell application "System Events" to key code 53' >/dev/null 2>&1 || true
  echo "menu opened and photographed"
else
  echo "could not open the menu from a script (no Accessibility here)"
fi
echo "PASS"

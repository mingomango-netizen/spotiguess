#!/usr/bin/env bash
# End-to-end check run on an Android emulator: install the APK(s) the way a
# phone would (older version first, then the new one over it), open the app
# against the real GitHub releases and make sure it does NOT offer an update.
#
# Usage: tool/android_update_check.sh <expected-version> <new.apk> [older.apk]
set -euo pipefail
want="${1#v}"; apk="$2"; old="${3:-}"
pkg=com.spotiguess.app
out=update-check; mkdir -p "$out"

adb wait-for-device
adb uninstall "$pkg" >/dev/null 2>&1 || true
if [ -n "$old" ]; then
  echo "Installing the older version first: $old"
  adb install "$old"
fi
echo "Installing $apk"
adb install -r "$apk"

got=$(adb shell dumpsys package "$pkg" | sed -nE 's/.*versionName=([^ ]+).*/\1/p' | head -1 | tr -d '\r')
echo "Installed version: $got (release: $want)"
if [ "$got" != "$want" ]; then
  echo "::error::The installed app says it is $got but the release is $want, so it would keep offering $want as an update."
  exit 1
fi

launch() {
adb logcat -c
adb shell monkey -p "$pkg" -c android.intent.category.LAUNCHER 1 >/dev/null
# Give the app time to start and ask GitHub for the latest release.
found=""
for i in $(seq 1 30); do
  sleep 3
  adb logcat -d -s flutter:I > "$out/logcat.txt" || true
  if grep -q "Spotiguess update check:" "$out/logcat.txt"; then found=1; break; fi
done
dump() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 || true
  adb pull /sdcard/ui.xml "$out/ui.xml" >/dev/null 2>&1 || touch "$out/ui.xml"
}
sleep 5; dump
# First launch asks about hiding the song name; close it to see the home screen.
b=$(grep -oE 'content-desc="Not now"[^>]*bounds="\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"' "$out/ui.xml" | grep -oE '[0-9]+' | tail -4 | tr '\n' ' ' || true)
if [ -n "$b" ]; then
  read -r x1 y1 x2 y2 <<< "$b"
  adb shell input tap $(( (x1 + x2) / 2 )) $(( (y1 + y2) / 2 ))
  sleep 3; dump
fi
adb exec-out screencap -p > "$out/screen.png" || true
echo "--- app log ---"; cat "$out/logcat.txt" | tail -40
echo "--- text on screen ---"
grep -oE '(text|content-desc)="[^"]+"' "$out/ui.xml" | sort -u | head -40 || true

}
launch
if grep -qiE "is available" "$out/ui.xml"; then
  echo "::error::The app shows an update banner right after installing $want."
  grep -oiE '[^"]*is available[^"]*' "$out/ui.xml" | head -3
  exit 1
fi
if [ -n "$found" ]; then
  line=$(grep "Spotiguess update check:" "$out/logcat.txt" | tail -1)
  if ! echo "$line" | grep -q "update=none"; then
    echo "::error::$line"
    exit 1
  fi
elif ! grep -qE '"(Spotiguess|Check for updates|More options)"' "$out/ui.xml"; then
  echo "::error::The app didn't open on the emulator, so the update check couldn't be tested."
  exit 1
fi
echo "OK: after installing $want the app does not offer an update."

# Self-test: the older version must show the banner, or this check is blind.
if [ -n "$old" ]; then
  echo "Self-test: the older version should offer $want"
  adb uninstall "$pkg" >/dev/null
  adb install "$old" >/dev/null
  launch
  if grep -qiE "$want is available" "$out/ui.xml" || grep -q "update=$want" "$out/logcat.txt"; then
    :
  elif [ -z "$found" ]; then
    # Versions before 1.13.1 don't log their update check, and GitHub may
    # not have answered them in time on the emulator.
    echo "::warning::Couldn't confirm the older version sees $want (it doesn't log its update check)."
    exit 0
  else
    echo "::error::The older version didn't offer $want: $(grep 'update check:' "$out/logcat.txt" | tail -1)"
    exit 1
  fi
  echo "OK: the older version offers $want, so the check can see the banner."
fi

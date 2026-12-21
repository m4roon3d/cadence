#!/usr/bin/env bash
# Walks the app through an emulator and prints small screenshots into the log.
P=dev.m4roon3d.cadence; N=0
shot() { sleep "${2:-2}"; adb exec-out screencap -p > /tmp/s.png; convert /tmp/s.png -resize 360x -quality 72 /tmp/s.jpg; echo "SHOT $1 $(base64 -w0 /tmp/s.jpg)"; }
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb shell am start -n $P/.MainActivity; shot 1-first 12
adb shell pm grant $P android.permission.RECORD_AUDIO
adb shell am force-stop $P; adb shell am start -n $P/.MainActivity; shot 2-setup 8
# Find a text box in another app before the bubble is on: uiautomator switches accessibility off while it looks.
adb shell am start -a android.intent.action.INSERT -t vnd.android.cursor.dir/contact; sleep 8
adb shell uiautomator dump /sdcard/u.xml; adb shell cat /sdcard/u.xml > /tmp/u.xml
XY=$(python3 - <<'PY'
import re
for m in re.finditer(r'<node[^>]*class="android.widget.EditText"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', open('/tmp/u.xml').read()):
    a=list(map(int,m.groups())); print((a[0]+a[2])//2,(a[1]+a[3])//2); break
PY
)
echo "TEXTBOX $XY"
adb shell settings put secure enabled_accessibility_services $P/$P.BubbleService; adb shell settings put secure accessibility_enabled 1; sleep 4
adb shell input tap $XY; shot 3-bubble 8
adb shell am broadcast -a $P.TRY --es raw "'um meet priya at 2 pm actually 3 pm'"; shot 4-written 9
adb shell am broadcast -a $P.TRY --es raw "'and bring cake'"; shot 5-again 5
W=$(adb shell dumpsys window windows | tr -d '\r' | grep -A25 "$P" | grep -m1 -oE "[fF]rame=\[[0-9]+,[0-9]+\]\[[0-9]+,[0-9]+\]"); echo "BUBBLE $W"
B=$(echo "$W" | grep -oE "[0-9]+" | xargs | awk '{print int(($1+$3)/2), int(($2+$4)/2)}')
adb shell input tap $B; shot 6-listening 1; shot 7-after 6
adb shell am start -n $P/.MainActivity; shot 8-home 5
S=$(adb shell wm size | grep -oE "[0-9]+x[0-9]+"); X=${S%x*}; Y=${S#*x}
adb shell input tap $((X/2)) $((Y*93/100)); shot 9-record 2; shot 10-later 8
adb logcat -d | grep -E "AndroidRuntime|flutter *:|E/.*cadence|FATAL|BubbleService" | tail -50

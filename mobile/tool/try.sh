#!/usr/bin/env bash
# Walks the app through an emulator and prints small screenshots into the log.
P=dev.m4roon3d.cadence; N=0
shot() { sleep "${2:-2}"; adb exec-out screencap -p > /tmp/s.png; convert /tmp/s.png -resize 360x -quality 72 /tmp/s.jpg; echo "SHOT $1 $(base64 -w0 /tmp/s.jpg)"; }
adb shell settings put global hide_error_dialogs 1; sleep 20; adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS >/dev/null
adb install -r build/app/outputs/flutter-apk/app-debug.apk
adb shell am start -n $P/.MainActivity; shot 1-first 12
adb shell pm grant $P android.permission.RECORD_AUDIO
adb shell am force-stop $P; adb shell am start -n $P/.MainActivity; shot 2-setup 8
S=$(adb shell wm size | grep -oE "[0-9]+x[0-9]+" | head -1); X=${S%x*}; Y=${S#*x}
adb shell input tap $((X*91/100)) $((Y*9/100)); sleep 4; adb shell uiautomator dump /sdcard/k.xml; adb shell cat /sdcard/k.xml > /tmp/k.xml
KEY=$(python3 -c "
import re
m=re.search(r'<node[^>]*class=\"android.widget.EditText\"[^>]*bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"',open('/tmp/k.xml').read()); a=list(map(int,m.groups())) if m else [0]*4; print((a[0]+a[2])//2,(a[1]+a[3])//2)")
echo "KEYBOX $KEY"; adb shell input keyevent BACK
# ---- The voice keyboard ----
at() { adb logcat -d -s CadenceTry | tr -d '\r' | grep " AT $1 " | tail -1 | awk '{print $(NF-1), $NF}'; }
press() { local p; p=$(at "$1"); echo "PRESS $1 at $p"; [ -n "$p" ] && adb shell input tap $p; }
FIELD='import re
for m in re.finditer(r"<node[^>]*class=\"android.widget.EditText\"[^>]*bounds=\"\[(\d+),(\d+)\]\[(\d+),(\d+)\]\"", open("/tmp/u.xml").read()):
    a=list(map(int,m.groups())); print((a[0]+a[2])//2,(a[1]+a[3])//2); break'
text() { adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb shell cat /sdcard/u.xml > /tmp/u.xml; echo "TEXT $1: $(python3 -c 'import re;print(re.findall(r"text=\"([^\"]*)\"[^>]*class=\"android.widget.EditText\"",open("/tmp/u.xml").read())[:2])')"; }
adb shell am force-stop $P; adb shell "run-as $P sh -c 'mkdir -p files && echo \"{\\\"key\\\":\\\"try\\\"}\" > files/cadence.json'"; adb shell run-as $P cat files/cadence.json
OLD=$(adb shell settings get secure default_input_method | tr -d '\r'); echo "OLD $OLD"
adb shell am start -a android.intent.action.INSERT -t vnd.android.cursor.dir/contact; sleep 8; text start; XY=$(python3 -c "$FIELD"); echo "FIELD $XY"
adb shell ime enable $P/.VoiceKeyboard; adb shell input tap $XY; sleep 3; adb shell ime set $P/.VoiceKeyboard; shot 3-panel 6
adb shell am broadcast -a $P.SAY --es raw "'um tomorrow we meet 3 pm possible or not'"; shot 4-preview 5
press Friendly; shot 5-friendly 4
press Insert; shot 6-inserted 4; text inserted; echo "NOW $(adb shell settings get secure default_input_method)"
adb shell ime set $P/.VoiceKeyboard; sleep 3; press Rewrite; shot 7-rewrite 5; press Insert; sleep 3; text rewritten
adb shell ime set $P/.VoiceKeyboard; sleep 3; press Talk; shot 8-listening 2; shot 9-after 7
adb shell input keyevent BACK; sleep 2
adb shell cmd uimode night yes; adb shell am start -n $P/.MainActivity; sleep 5; adb shell input tap $((X*91/100)) $((Y*9/100)); sleep 3; adb shell input tap $KEY; shot 10-password 5
adb shell input keyevent BACK; sleep 1; adb shell input keyevent BACK; shot 11-home 3
adb shell am start -a android.intent.action.INSERT -t vnd.android.cursor.dir/contact; sleep 4; adb shell input tap $XY; sleep 3; adb shell am broadcast -a $P.SAY --es raw "'um tomorrow we meet 3 pm possible or not'"; shot 12-darkpreview 5
adb logcat -d | grep -E "FATAL|AndroidRuntime: |E/.*cadence|E flutter" | grep -v "VM exiting\|Calling main\|START\|Using default\|lock prof\|Shutting" | tail -30

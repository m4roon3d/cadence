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
# ---- New: hold to talk, replying to a shared message, hold to send, the tile ----
hold() { local p; p=$(at "$1"); echo "HOLD $1 at $p"; [ -n "$p" ] && adb shell input swipe $p $p ${2:-1500}; }
adb shell input keyevent BACK; sleep 1; adb shell input keyevent BACK; sleep 1; adb shell cmd uimode night no
adb shell am start -n $P/.MainActivity -a android.intent.action.SEND -t text/plain --es android.intent.extra.TEXT "'Are you free for a call at 3 today?'"; shot 13-replying 6
CON=$(adb shell cmd package resolve-activity --brief -a android.intent.action.INSERT -t vnd.android.cursor.dir/contact | tail -1 | cut -d/ -f1 | tr -d '\r'); adb shell am force-stop $CON
adb shell am start -a android.intent.action.INSERT -t vnd.android.cursor.dir/contact; sleep 6; adb shell input tap $XY; sleep 3; adb shell ime set $P/.VoiceKeyboard; sleep 2; adb shell input tap $XY; shot 14-reply-pill 5
(sleep 1; adb shell screencap -p /sdcard/h.png) & hold Talk 2500; wait; adb exec-out cat /sdcard/h.png > /tmp/s.png; convert /tmp/s.png -resize 360x -quality 72 /tmp/s.jpg; echo "SHOT 15-holding $(base64 -w0 /tmp/s.jpg)"
shot 16-released 6
adb shell am broadcast -a $P.SAY --es raw "'yes free'"; sleep 5; hold Insert 1200; shot 17-sent 4; text sent
echo "TILE $(adb shell dumpsys package $P | grep -c TalkTile) WIDGET $(adb shell dumpsys package $P | grep -c TalkWidget)"
adb shell cmd statusbar add-tile $P/.TalkTile; sleep 2; adb shell cmd statusbar click-tile $P/.TalkTile; shot 18-tile 6
adb shell input keyevent BACK
# ---- Meetings, to-dos, read aloud ----
cat > /tmp/find.py <<'PY'
import re,sys
for n in re.findall(r'<node[^>]*>', open('/tmp/u.xml').read()):
    if 'text="%s"' % sys.argv[1] in n or 'content-desc="%s"' % sys.argv[1] in n:
        a=list(map(int,re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]',n).groups())); print((a[0]+a[2])//2,(a[1]+a[3])//2); break
PY
tapui() { adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb shell cat /sdcard/u.xml > /tmp/u.xml; local p; p=$(python3 /tmp/find.py "$1"); echo "TAPUI $1 at $p"; [ -n "$p" ] && adb shell input tap $p; }
adb shell pm grant $P android.permission.POST_NOTIFICATIONS
adb shell am start -n $P/.MainActivity -a dev.m4roon3d.cadence.MEET --ez start true; shot 19-recording 8
adb shell dumpsys activity services $P | grep -c MeetingService | sed 's/^/MEETSERVICE /'
adb shell input tap $((X*82/100)) $((Y*25/100)); shot 20-meetings 10
echo "MEETING $(adb shell run-as $P cat files/cadence.json | grep -o '"meetings":\[{[^]]*' | grep -o '"title":"[^"]*"\|"status":"[a-z]*"' | tr '\n' ' ')"
adb shell am start -n $P/.MainActivity -a dev.m4roon3d.cadence.TODOS; sleep 4; adb shell input tap $((X/2)) $((Y*21/100)); sleep 1; adb shell input text "Stretch%sin%s1%sminute"; adb shell input keyevent 66; shot 22-todos 3
adb shell dumpsys alarm | grep -B1 -A2 "dev.m4roon3d.cadence" | grep -v "^--" | head -8 | sed "s/^/ALARM /"; sleep 75; adb logcat -d -s CadenceRemind | tail -5 | sed "s/^/REMLOG /"; adb shell cmd statusbar expand-notifications; shot 23-reminder 3; echo "REMINDER $(adb shell dumpsys notification --noredact | grep -c 'android.title=String (Stretch)')"; adb shell cmd statusbar collapse
adb shell am start -n $P/.ReadActivity -a android.intent.action.PROCESS_TEXT -t text/plain --es android.intent.extra.PROCESS_TEXT "'Hi team, the launch moves to Friday because the payments review is not done. Please send your notes by Thursday evening.'"; shot 24-read 5
press Summarise; shot 25-summary 6
echo "READ $(adb shell cmd package query-activities -a android.intent.action.PROCESS_TEXT -t text/plain | grep -c 'dev.m4roon3d.cadence')"
# ---- Voice notes and imported audio ----
if command -v ffmpeg >/dev/null; then
  adb shell pm grant $P android.permission.READ_MEDIA_AUDIO
  ffmpeg -loglevel error -f lavfi -i "sine=frequency=330:duration=6" -c:a libopus /tmp/note.ogg -y && adb push /tmp/note.ogg /sdcard/Music/note.ogg >/dev/null
  ffmpeg -loglevel error -f lavfi -i "sine=frequency=330:duration=8" -c:a aac /tmp/call.m4a -y && adb push /tmp/call.m4a /sdcard/Music/call.m4a >/dev/null
  for f in note.ogg call.m4a; do adb shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file:///sdcard/Music/$f >/dev/null; done; sleep 4
  for f in note.ogg call.m4a; do
    ID=$(adb shell content query --uri content://media/external/audio/media --projection _id:_display_name | grep "$f" | sed -E 's/.*_id=([0-9]+).*/\1/' | head -1 | tr -d '\r')
    T=$([ $f = note.ogg ] && echo audio/ogg || echo audio/mp4)
    echo "SHARE $f id=$ID"
    adb shell am start -n $P/.MainActivity -a android.intent.action.SEND -t $T --eu android.intent.extra.STREAM content://media/external/audio/media/$ID --grant-read-uri-permission; shot 26-$f 8
  done
  adb logcat -d -s CadenceImport | tail -4 | sed "s/^/IMPLOG /"
  echo "IMPORTS $(adb shell run-as $P cat files/cadence.json | grep -o '"kind":"[a-z]*","mime":"[a-z/]*"' | tr '\n' ' ')"
  adb shell input keyevent BACK
fi
adb logcat -d | grep -E "FATAL|AndroidRuntime: |E/.*cadence|E flutter" | grep -v "VM exiting\|Calling main\|START\|Using default\|lock prof\|Shutting" | tail -30

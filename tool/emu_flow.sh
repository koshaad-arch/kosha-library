#!/bin/bash
# Runs inside the emulator job: import a list, check the dashboard reacts to
# status changes, then open the Monthly TBR planner, suggestions and share image.
# (The older e-reader flow is in emu_flow_full.sh.)
set -x
dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb pull /sdcard/ui.xml /tmp/ui.xml >/dev/null 2>&1; }
tap() { for k in 1 2 3 4 5; do dump; xy=$(python3 tool/tap_text.py /tmp/ui.xml "$1") && { adb shell input tap $xy; return 0; }; sleep 3; done; echo "NOT FOUND: $1"; return 1; }
tiles() { dump; echo "TILES $1: $(python3 -c "
import re,html,sys
x=open('/tmp/ui.xml',encoding='utf-8',errors='ignore').read()
t=[html.unescape(m) for m in re.findall(r'content-desc=\"([^\"]*)\"',x)]
print(' | '.join(s.replace(chr(10),' ') for s in t if any(k in s for k in ['books owned','books read','reading now','not read','wishlist','pages read','on your shelf'])))
")" | tee -a tiles.txt; }
adb install -r app.apk
adb push tool/sample_library.csv /sdcard/Download/my-library.csv
adb shell monkey -p com.koshagandhi.kosha_library -c android.intent.category.LAUNCHER 1
sleep 25
# the emulator's own launcher sometimes says "isn't responding": close that first
nodialog() {
  adb shell am force-stop com.google.android.apps.nexuslauncher; sleep 2
  adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS >/dev/null 2>&1
  adb shell monkey -p com.koshagandhi.kosha_library -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 4
}
nodialog
tap "Upload a CSV or Excel list" ; sleep 6
tap "my-library" || { tap "Downloads"; sleep 3; tap "my-library"; }
sleep 12
adb exec-out screencap -p > shot1-imported.png
tiles "after import"
back() { tap "Back" || adb shell input keyevent 4; sleep 3; }
tapn() { for k in 1 2 3 4 5; do dump; xy=$(python3 tool/tap_text.py /tmp/ui.xml "$1" "$2") && { adb shell input tap $xy; return 0; }; sleep 3; done; echo "NOT FOUND: $1 #$2"; return 1; }
# Library: four tabs + one Filter panel
nodialog
tap "Library" ; sleep 3
adb exec-out screencap -p > shot2-list.png
tap "To read" ; sleep 2
tap "Filter" ; sleep 3
adb exec-out screencap -p > shot2b-filter.png
tap "I own it" ; sleep 1
tap "Show" ; sleep 3
adb exec-out screencap -p > shot2c-filtered.png
# book page: Reading / My notes / Details (search first so the book is on screen)
adb shell input tap 400 368 ; sleep 1
adb shell input text "Brief" ; sleep 2
adb shell input keyevent 111 ; sleep 2
adb exec-out screencap -p > shot2d-search.png
tap "A Brief History in Time" ; sleep 4
adb exec-out screencap -p > shot3-detail.png
tapn "Reading" 1 ; sleep 2
adb exec-out screencap -p > shot3b-reading-set.png
tap "My notes" ; sleep 2
adb exec-out screencap -p > shot3c-notes.png
tap "Details" ; sleep 2
adb exec-out screencap -p > shot3d-details.png
back
tap "Home" ; sleep 3
adb exec-out screencap -p > shot4-after-reading.png
# Plan: monthly TBR and one Share button
tap "Plan" ; sleep 3
adb exec-out screencap -p > shot6-tbr-setup.png
tap "Plan my" ; sleep 4
adb exec-out screencap -p > shot7-tbr-plan.png
tap "Share · image or Reel" ; sleep 3
adb exec-out screencap -p > shot8-share.png
tap "Image" ; sleep 6
adb exec-out screencap -p > shot8b-image.png
back
tap "Stats" ; sleep 3
adb exec-out screencap -p > shot9-stats.png
tap "Habits" ; sleep 2
adb exec-out screencap -p > shot10-habits.png

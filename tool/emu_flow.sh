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
tap "Upload a CSV or Excel list" ; sleep 6
tap "my-library" || { tap "Downloads"; sleep 3; tap "my-library"; }
sleep 12
adb exec-out screencap -p > shot1-imported.png
tiles "after import"
back() { tap "Back" || adb shell input keyevent 4; sleep 3; }
totop() { for k in 1 2 3 4; do adb shell input swipe 540 900 540 1800 300; sleep 1; done; }
# open an unread book from the "owned, not read" tile and change its status
tap "owned, not read" ; sleep 3
adb exec-out screencap -p > shot2-list.png
tap "A Brief History in Time" ; sleep 4
adb exec-out screencap -p > shot3-detail.png
tap "Reading" ; sleep 2
adb exec-out screencap -p > shot3b-reading-set.png
back ; totop
tiles "after Reading"
adb exec-out screencap -p > shot4-after-reading.png
tap "reading now" ; sleep 3
tap "A Brief History in Time" ; sleep 4
tap "Did not finish" ; sleep 2
back ; totop
tiles "after DNF"
adb exec-out screencap -p > shot5-after-dnf.png
# Monthly TBR
tap "Plan a monthly TBR" ; sleep 3
adb exec-out screencap -p > shot6-tbr-setup.png
tap "Plan my" ; sleep 4
adb exec-out screencap -p > shot7-tbr-plan.png
tap "Share for Instagram" ; sleep 6
adb exec-out screencap -p > shot8-share.png
back ; back
tiles "back on shelf"
tap "What should I read next?" ; sleep 4
adb exec-out screencap -p > shot9-suggest.png
tap "☕ Cozy" ; sleep 2
adb exec-out screencap -p > shot10-cozy.png

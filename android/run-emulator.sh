#!/usr/bin/env bash
set -euo pipefail
mkdir -p android/results
adb install android/app/build/outputs/apk/debug/app-debug.apk
adb install android/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
adb shell cmd connectivity airplane-mode enable
adb shell svc wifi disable
adb shell svc data disable
adb shell dumpsys connectivity | grep -i 'active default network' || true
adb shell pm grant cn.fitcalendar.training android.permission.CAMERA
adb shell dumpsys webviewupdate | head -12
adb logcat -c
function collect_screens() {
  for step in home camera photo confirm count report; do
    if adb shell run-as cn.fitcalendar.training test -f "files/$step.png"; then
      adb exec-out run-as cn.fitcalendar.training cat "files/$step.png" >"android/results/$step.png"
    fi
  done
}
trap 'collect_screens; adb exec-out screencap -p >android/results/end.png; adb logcat -d -s chromium AndroidRuntime TestRunner >android/results/log.txt; cat android/results/log.txt | tail -60' EXIT
adb shell am instrument -w cn.fitcalendar.training.test/androidx.test.runner.AndroidJUnitRunner | tee android/results/tests.txt
grep -q 'OK (' android/results/tests.txt

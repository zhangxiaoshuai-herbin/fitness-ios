#!/usr/bin/env bash
set -euo pipefail
mkdir -p android/results
adb install android/app/build/outputs/apk/debug/app-debug.apk
adb install android/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
adb shell cmd connectivity airplane-mode enable
adb shell wm size 720x1600
adb shell wm density 280
adb shell svc wifi disable
adb shell svc data disable
adb shell dumpsys connectivity | grep -i 'active default network' || true
adb shell pm grant cn.fitcalendar.training android.permission.CAMERA
adb shell dumpsys webviewupdate | head -12
adb logcat -c
adb logcat -s TestRunner chromium AndroidRuntime TrainingPose >android/results/log.txt &
logger_pid=$!
function collect_screens() {
  for step in home camera photo confirm count report fallback crossing lanes left right pushup; do
    if adb shell run-as cn.fitcalendar.training test -f "files/$step.png"; then
      adb exec-out run-as cn.fitcalendar.training cat "files/$step.png" >"android/results/$step.png"
    fi
  done
}
trap 'kill "$logger_pid" 2>/dev/null || true; tail -60 android/results/log.txt; collect_screens; adb exec-out screencap -p >android/results/end.png' EXIT
adb shell am instrument -w cn.fitcalendar.training.test/androidx.test.runner.AndroidJUnitRunner | tee android/results/tests.txt
grep -q 'OK (' android/results/tests.txt

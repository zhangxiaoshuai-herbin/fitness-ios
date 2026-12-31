#!/usr/bin/env bash
# Only run on a fresh disposable emulator. No uninstall, clear or backup/restore.
set -euo pipefail
suite="${1:-all}"
case "$suite" in
  all|turn|replay|pulldown|bench|capture|review|rack|weight|timer) ;;
  *) echo "Unknown trial suite" >&2; exit 2 ;;
esac
[[ "$(adb shell getprop ro.kernel.qemu | tr -d '\r')" == 1 ]]
mkdir -p upgrade-results
pkg=cn.fitcalendar.training.trial
legacy=cn.fitcalendar.training
if adb shell pm list packages | tr -d '\r' | grep -Fx -e "package:$pkg" -e "package:$legacy"; then
  echo "Expected a clean emulator"; exit 1
fi
adb install check/legacy.apk
adb install check/baseline.apk
adb install check/test.apk
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
adb shell am start -W -a android.intent.action.MAIN -c android.intent.category.HOME
sleep 6
adb shell wm size 720x1600
sleep 3
adb shell wm density 280
sleep 5
# Boot-complete does not guarantee telephony has registered its service.
for service in phone wifi connectivity; do
  for attempt in {1..30}; do
    if adb shell service check "$service" | grep -Fq ': found'; then break; fi
    sleep 2
  done
  adb shell service check "$service" | tee -a upgrade-results/services.txt | grep -F ': found'
done
adb shell cmd connectivity airplane-mode enable
adb shell svc wifi disable
adb shell svc data disable
adb shell dumpsys connectivity | grep -i 'active default network' || true
adb logcat -c
adb logcat -s TestRunner chromium AndroidRuntime >upgrade-results/log.txt &
logger=$!
trap 'kill "$logger" || true; tail -55 upgrade-results/log.txt; adb exec-out screencap -p >upgrade-results/end.png || true' EXIT
function version_code() {
  adb shell dumpsys package "$1" | sed -n 's/^ *versionCode=\([0-9]*\).*/\1/p' | sed -n '1p'
}
function run_test() {
  adb shell am instrument -w -e fixtureExport 1 -e class "cn.fitcalendar.training.OfflineTrainingTest#$1" "$pkg.test/androidx.test.runner.AndroidJUnitRunner" | tee "upgrade-results/$1.txt"
  if ! grep -Fq 'OK (1 test)' "upgrade-results/$1.txt"; then
    # The release target is not debuggable. Only pull the generated, muted
    # public squat fixture from this clean CI emulator, never any user files.
    if [[ "$1" == recordedReport || "$1" == reviewBeforeFinishingWorkout ]]; then
      adb pull "/sdcard/Android/data/$pkg/files/fixture.webm" upgrade-results/fixture.webm || true
    fi
    return 1
  fi
}
function report_digest() {
  sed -n "s/.*$1 upgrade report //p" upgrade-results/log.txt | tail -1 | tr -d '\r'
}
legacy_path="$(adb shell pm path "$legacy")"
[[ "$legacy_path" == package:* ]]
before="$(version_code "$pkg")"
[[ "$before" == 94 ]]
run_test saveBeforeUpgrade
adb shell am force-stop "$pkg"
adb install -r check/current.apk
after="$(version_code "$pkg")"
[[ "$after" -gt "$before" && "$legacy_path" == "$(adb shell pm path "$legacy")" ]]
run_test readAfterUpgrade
first="$(report_digest Before)"
last="$(report_digest After)"
[[ -n "$first" && "$first" == "$last" ]]
# Each suite starts with the same signed v94 upgrade and data checks.
# Keep long decoder runs separate from the live recorder and its draft.
if [[ "$suite" == all || "$suite" == bench ]]; then
  run_test benchBar
  run_test benchFront
  run_test benchCovered
fi
if [[ "$suite" == all || "$suite" == pulldown ]]; then
  run_test pulldown
  run_test pulldownOcclusion
fi
if [[ "$suite" == all || "$suite" == replay ]]; then
  run_test repeatedCueReplay
  run_test movedDuringPhotoConfirm
  run_test displacedOpeningReplay
  run_test preparedFrameReplay
fi
if [[ "$suite" == all || "$suite" == turn ]]; then
  run_test turnReplay
  run_test crossing
  run_test firstRiseReplay
fi
if [[ "$suite" == all || "$suite" == capture ]]; then
  run_test recordedReport
  run_test thighReplay
fi
if [[ "$suite" == all || "$suite" == review ]]; then
  run_test reviewBeforeFinishingWorkout
  run_test crossing
fi
if [[ "$suite" == all || "$suite" == weight ]]; then
  run_test consecutiveWeightedReviews
fi
if [[ "$suite" == all || "$suite" == timer ]]; then
  run_test timedTripodSet
fi
if [[ "$suite" == all || "$suite" == rack ]]; then
  run_test automaticTripodGuide
  run_test towerOnEitherSide
  run_test rackCalibration
fi
echo "Trial $before -> $after preserved full report $last; legacy still installed" | tee upgrade-results/verified.txt

#!/usr/bin/env bash
set -euo pipefail
mkdir -p android/results
suite="${1:-all}"
case "$suite" in
  endings) methods=(terminalReplay oneTopReplay) ;;
  saved) methods=(sessionReplay openingReplay) ;;
  unfinished) methods=(unfinishedReplay) ;;
  replay) methods=(recordedReplay) ;;
  sets) methods=(consecutiveSets) ;;
  capture) methods=(recordedReport) ;;
  rack) methods=(rackCalibration) ;;
  timing) methods=(heldReplay) ;;
  sparse) methods=(sparseReplay regularReplay) ;;
  single) methods=(scopedOrigin offlineReport) ;;
  pushup|pushup14) methods=(pushup) ;;
  multi) methods=(parallelLanes crossing) ;;
  all) methods=(scopedOrigin offlineReport pushup parallelLanes crossing recordedReport rackCalibration consecutiveSets recordedReplay sessionReplay openingReplay unfinishedReplay terminalReplay oneTopReplay heldReplay sparseReplay regularReplay) ;;
  *) exit 2 ;;
esac
adb install android/app/build/outputs/apk/debug/app-debug.apk
adb install android/app/build/outputs/apk/androidTest/debug/app-debug-androidTest.apk
# Let the virtual home screen settle before reconfiguring the display.
adb shell input keyevent KEYCODE_WAKEUP
adb shell wm dismiss-keyguard
adb shell am start -W -a android.intent.action.MAIN -c android.intent.category.HOME
sleep 6
adb shell wm size 720x1600
sleep 3
adb shell wm density 280
sleep 5
adb shell cmd connectivity airplane-mode enable
adb shell svc wifi disable
adb shell svc data disable
adb shell dumpsys connectivity | grep -i 'active default network' || true
adb shell pm grant cn.fitcalendar.training android.permission.CAMERA
adb shell dumpsys webviewupdate | head -12
adb logcat -c
adb logcat -b main -b system -b crash -s TestRunner chromium AndroidRuntime TrainingPose MediaCodec CCodec CCodecConfig Codec2Client ACodec MediaCodecVideoDecoder goldfish-address-space codec2.vendor.base libc:F DEBUG:F >>android/results/log.txt &
logger_pid=$!
(
  while :;do
    date -u
    ps -eo pid,rss,pcpu,stat,comm | grep -E 'qemu|emulator' || true
    timeout 4 adb shell date -u || break
    timeout 5 adb exec-out screencap -p >"android/results/live-$(date +%s).png" || break
    sleep 5
  done
) >android/results/host.txt 2>&1 &
monitor_pid=$!
function collect_screens() {
  timeout 5 adb get-state 2>/dev/null | grep -qx device || return 0
  if [[ "$suite" == capture || "$suite" == sets || "$suite" == all ]] && adb shell run-as cn.fitcalendar.training test -f files/fixture.webm; then
    adb exec-out run-as cn.fitcalendar.training cat files/fixture.webm >android/results/fixture.webm
  fi
  for step in rackReady rackBlocked replay session opening unfinished terminal oneTop held sparse regular home camera headsetBlocked photo confirm count report fallback crossing lanes left right pushup recording finish recordPick recordCount recordReport compareLow compareReturn setsSaved setsStart setsNext setsReport setsEdit; do
    if [[ ! -s "android/results/$step.png" ]] && adb shell run-as cn.fitcalendar.training test -f "files/$step.png"; then
      adb exec-out run-as cn.fitcalendar.training cat "files/$step.png" >"android/results/$step.png"
    fi
  done
}
trap 'kill "$monitor_pid" "$logger_pid" 2>/dev/null || true; tail -60 android/results/log.txt; collect_screens; adb exec-out screencap -p >android/results/end.png' EXIT
# Give each recording a fresh WebView process and retain evidence even if
# the emulator disconnects later. The save/reload test stays in one session.
: >android/results/tests.txt
for method in "${methods[@]}"; do
  adb shell am instrument -w -e class "cn.fitcalendar.training.OfflineTrainingTest#$method" cn.fitcalendar.training.test/androidx.test.runner.AndroidJUnitRunner | tee "android/results/$method.txt"
  cat "android/results/$method.txt" >>android/results/tests.txt
  collect_screens
  grep -q 'OK (1 test)' "android/results/$method.txt"
done

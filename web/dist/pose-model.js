'use strict';

// A dedicated worker keeps pose inference off the recording/UI thread.
// All four dependencies are immutable, hash-checked static resources on this
// site's origin. Images only cross the local structured-clone boundary.
importScripts('./training-appearance.js');
let detector;
async function prepare(minPoseDetectionConfidence=0.4) {
  const {PoseLandmarker} = await import('/pose/vision_bundle.mjs');
  const base = new URL('/pose/', self.location.href).href;
  detector = await PoseLandmarker.createFromOptions({
    wasmLoaderPath: base+'vision_wasm_internal.js',
    wasmBinaryPath: base+'vision_wasm_internal.wasm'
  }, {
    baseOptions: {modelAssetPath: base+'pose_landmarker_lite.task', delegate:'CPU'},
    runningMode:'IMAGE', numPoses:5, minPoseDetectionConfidence, minPosePresenceConfidence:0.45
  });
}

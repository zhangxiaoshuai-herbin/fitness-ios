'use strict';

// A dedicated worker keeps pose inference off the recording/UI thread.
// All four dependencies are immutable, hash-checked static resources on this
// site's origin. Images only cross the local structured-clone boundary.
importScripts('./training-appearance.js');
let detector;
async function prepare() {
  const {PoseLandmarker} = await import('/pose/vision_bundle.mjs');
  const base = new URL('/pose/', self.location.href).href;
  detector = await PoseLandmarker.createFromOptions({
    wasmLoaderPath: base+'vision_wasm_internal.js',
    wasmBinaryPath: base+'vision_wasm_internal.wasm'
  }, {
    baseOptions: {modelAssetPath: base+'pose_landmarker_lite.task', delegate:'CPU'},
    runningMode:'IMAGE', numPoses:5, minPoseDetectionConfidence:0.4, minPosePresenceConfidence:0.45
  });
}
let surface, context;
self.onmessage = async ({data}) => {
  const {image} = data;
  try {
    if (!image) {
      await prepare();
      self.postMessage({ready:true});
      return;
    }
    if (!surface || surface.width!==image.width || surface.height!==image.height) {
      surface = new OffscreenCanvas(image.width,image.height);
      context = surface.getContext('2d',{willReadFrequently:true});
    }
    context.drawImage(image,0,0);
    const {landmarks} = detector.detect(image);
    const people=OutfitMatcher.people(context.getImageData(0,0,image.width,image.height),landmarks);
    if(data.check){
      const match=OutfitMatcher.match(data.check,people);
      self.postMessage({match: match==null ? null : people[match].box, count:people.length});
    } else {
      // Show numbered candidates on the frozen frame. No face coordinates
      // or skeleton data ever leave this worker.
      self.postMessage({options:people.map((person,i)=>({
        box:person.box, cue:OutfitMatcher.reference(people,i)
      }))});
    }
  } catch {
    self.postMessage({failed:true});
  } finally {
    if(image) { image.close(); context?.clearRect(0,0,surface.width,surface.height); }
  }
};

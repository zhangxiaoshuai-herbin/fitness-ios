'use strict';
importScripts('./pose-model.js');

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
      let retry=null;
      if(data.allowRetry && match==null){
        const evidence=OutfitMatcher.reconsider(data.check,people,landmarks,image.width/image.height);
        if(evidence && !evidence.flip)retry=evidence.box;
        if(evidence?.flip && typeof surface.transferToImageBitmap==='function'){
          // Recheck the same pixels mirrored. Do not choose either original
          // skeleton just because the two boxes overlap.
          context.setTransform(-1,0,0,1,surface.width,0);
          context.drawImage(image,0,0);context.resetTransform();
          const flipped=surface.transferToImageBitmap();
          try{
            context.drawImage(flipped,0,0);
            const bits=context.getImageData(0,0,image.width,image.height);
            const others=OutfitMatcher.people(bits,detector.detect(flipped).landmarks);
            if(OutfitMatcher.verifyFlip(data.check,others,evidence.box))retry=evidence.box;
          }finally{flipped.close();}
        }
      }
      self.postMessage({match: match==null ? null : people[match].box, count:people.length, retry});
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

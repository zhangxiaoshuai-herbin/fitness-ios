'use strict';
importScripts('./pose-model.js','./rep-cycles.js');
const liveCoach=RepCycles.live();

let surface, context;
function openingMatch(image,cue){
  // Independent checks against the original outfit. Refuse an extra
  // skeleton even when one candidate looks much closer.
  const canvas=new OffscreenCanvas(image.width,image.height);
  const c=canvas.getContext('2d',{willReadFrequently:true});
  try{
    c.drawImage(image,0,0);
    const poses=detector.detect(image).landmarks;
    if(poses.length!==1)return null;
    const people=OutfitMatcher.people(c.getImageData(0,0,image.width,image.height),poses);
    return OutfitMatcher.match(cue,people)===0?people[0].box:null;
  }finally{canvas.width=canvas.height=0;}
}
self.onmessage = async ({data,ports}) => {
  if(data.opening){
    const [a,b]=data.opening, port=ports[0];
    try{
      const first=openingMatch(a,data.check);
      const second=first && openingMatch(b,data.check);
      port.postMessage(first && second ? {first,second} : null);
    }catch{port.postMessage(null);}
    finally{a.close();b.close();port.close();}
    return;
  }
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
      let coach=null;
      if(data.coach && match===0 && people.length===1 && landmarks.length===1 && !retry){
        coach=liveCoach.observe(data.coach,data.clock,landmarks[0],image.width,image.height);
      }else liveCoach.reset();
      self.postMessage({match: match==null ? null : people[match].box, count:people.length, retry,coach});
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

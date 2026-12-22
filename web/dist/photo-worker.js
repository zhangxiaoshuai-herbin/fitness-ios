'use strict';
importScripts('./pose-model.js','./rep-cycles.js','./review-tracking.js');
const liveCoach=RepCycles.live();

let surface, context, prior;
function verifySquat(image,data,people,poses,pixels){
  const {width:w,height:h}=image;
  if(!data.allowRetry || !prior || data.coach?.kind!=='squat' ||
      prior.token!==data.coach.token || prior.run<3 || !(data.clock>prior.at && data.clock-prior.at<=.21) ||
      poses.length<1 || poses.length>2)return;
  const views=poses.map((pose,i)=>({pose,body:ReviewTracking.body(pose,people[i],w,h)}));
  if(views.some(v=>!v.body?.shirt))return;
  // Recheck this exact picture only. Never switch to a different
  // timestamp, or to the nearest of two overlapping lifters.
  const w2=Math.round(w*.87),h2=Math.round(h*.87);
  const small=new OffscreenCanvas(w2,h2);
  small.getContext('2d',{alpha:false}).drawImage(image,0,0,w2,h2);
  const frame=small.transferToImageBitmap();
  try{
    const found=detector.detect(frame).landmarks;
    if(found.length!==1)return;
    const pose=found[0],people2=OutfitMatcher.people(pixels,found);
    if(OutfitMatcher.match(data.check,people2)!==0)return;
    const body=ReviewTracking.body(pose,people2[0],w,h);
    if(!body?.shirt || !ReviewTracking.sameSide(poses[0],pose,w,h,body.span))return;
    if(poses.length===2){
      if(!views.every(v=>ReviewTracking.agrees(poses,pose,w,h,v.body,body)) &&
          !ReviewTracking.sameSquat([...views,{pose,body}],w,h))return;
    }else if(!ReviewTracking.agrees([poses[0],pose],pose,w,h,views[0].body,body))return;
    const planted=[27,28].some(i=>[prior.pose[i],pose[i],...poses.map(p=>p[i])].every(p=>
      p?.visibility>=.65 && (p.presence??1)>=.65 &&
      Math.hypot((p.x-pose[i].x)*w,(p.y-pose[i].y)*h)<.055*Math.min(w,h)));
    if(!planted)return;
    return {person:people2[0],pose};
  }finally{frame.close();small.width=small.height=0;}
}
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
    const pixels=context.getImageData(0,0,image.width,image.height);
    let people=OutfitMatcher.people(pixels,landmarks);
    if(data.check){
      let match=OutfitMatcher.match(data.check,people),points=landmarks;
      const verified=match==null && verifySquat(image,data,people,landmarks,pixels);
      if(verified){people=[verified.person];points=[verified.pose];match=0;}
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
      if(data.coach && match===0 && people.length===1 && points.length===1 && !retry){
        const connected=prior && prior.token===data.coach.token && data.clock>prior.at && data.clock-prior.at<=.21;
        prior={pose:{27:points[0][27],28:points[0][28]},
          at:data.clock,token:data.coach.token,run:verified?0:connected?prior.run+1:1};
        coach=liveCoach.observe(data.coach,data.clock,points[0],image.width,image.height);
      }else {prior=null;liveCoach.reset();}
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

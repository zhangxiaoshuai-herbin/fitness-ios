'use strict';
importScripts('./pose-model.js','./rep-cycles.js','./review-tracking.js');
const liveCoach=RepCycles.live();

let surface, context, prior;
function reflectedView(image,withColors=false){
  context.setTransform(-1,0,0,1,image.width,0);
  try{context.drawImage(image,0,0);}finally{context.resetTransform();}
  const flipped=surface.transferToImageBitmap();
  try{
    const poses=detector.detect(flipped).landmarks;
    if(!withColors)return {poses};
    context.drawImage(flipped,0,0);
    return {poses,people:OutfitMatcher.people(context.getImageData(0,0,image.width,image.height),poses)};
  }
  finally{flipped.close();}
}
// Require three observations from this same squat before any recheck.
// A verified correction permits at most one more within 300 ms. It
// cannot extend its own window, even if the next frame is also scaled.
function canRecheck(data){
  return data.allowRetry && prior && prior.kind==='squat' && data.coach?.kind==='squat' &&
    prior.token===data.coach.token && data.clock>prior.at && data.clock-prior.at<=.21 &&
    (prior.run>=3 || (prior.checkedAt!=null && data.clock-prior.checkedAt<=.30));
}
function verifyReturn(data,poses,people,flipped,pixels){
  if(!canRecheck(data) || poses.length!==1 || flipped.length!==1)return;
  const {width:w,height:h}=pixels;
  const pose=ReviewTracking.unflip(flipped[0]);
  const [person]=OutfitMatcher.people(pixels,[pose]);
  const a=ReviewTracking.body(poses[0],people[0],w,h),b=ReviewTracking.body(pose,person,w,h);
  if(OutfitMatcher.match(data.check,[person])!==0 ||
      !ReviewTracking.agrees([poses[0],pose],pose,w,h,a,b) ||
      !ReviewTracking.sameSide(poses[0],pose,w,h,b.span))return;
  if(planted(pose,poses,w,h))return {person,pose};
}
function planted(pose,poses,w,h){
  return [27,28].some(i=>[prior.pose[i],pose[i],...poses.map(p=>p[i])].every(p=>
    p?.visibility>=.65 && (p.presence??1)>=.65 &&
    Math.hypot((p.x-pose[i].x)*w,(p.y-pose[i].y)*h)<.055*Math.min(w,h)));
}
function verifySquat(image,data,people,poses,pixels,mirror,review){
  const {width:w,height:h}=image;
  if(!canRecheck(data) || poses.length<1 || poses.length>2)return;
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
    // A second pose near upright may be the same body. Never choose
    // between detections. Require the original pair, a scaled pair and
    // one opposite view to agree, including a previously planted foot.
    if(!prior.bent && poses.length===2 && found.length===2 && prior.run>=3){
      const members=OutfitMatcher.people(pixels,found);
      const evidence=OutfitMatcher.reconsider(data.check,people,poses,w/h);
      if(!evidence?.flip || !OutfitMatcher.reconsider(data.check,members,found,w/h)?.flip)return;
      const flipped=mirror();
      if(!OutfitMatcher.verifyFlip(data.check,flipped.people,evidence.box))return;
      const pose=ReviewTracking.unflip(flipped.poses[0]);
      const [person]=OutfitMatcher.people(pixels,[pose]);
      const body=ReviewTracking.body(pose,person,w,h);
      if(!body || OutfitMatcher.match(data.check,[person])!==0)return;
      for(const [estimates,looks] of [[poses,people],[found,members]]){
        for(const [i,p] of estimates.entries()){
          const b=ReviewTracking.body(p,looks[i],w,h);
          if(!ReviewTracking.agrees(estimates,pose,w,h,b,body) ||
              !ReviewTracking.sameSide(p,pose,w,h,body.span))return;
        }
      }
      if(!planted(pose,[...poses,...found],w,h))return;
      return {person,pose};
    }
    if(found.length!==1)return;
    const pose=found[0],people2=OutfitMatcher.people(pixels,found);
    if(OutfitMatcher.match(data.check,people2)!==0){
      // A low-contrast outfit can fail the scaled view at lockout.
      // Only a solo, spatially consistent view allows a mirror check.
      review.solo=poses.length===1 && ReviewTracking.agrees([poses[0],pose],pose,w,h,
        views[0].body,ReviewTracking.body(pose,people2[0],w,h)) && planted(pose,poses,w,h);
      return;
    }
    const body=ReviewTracking.body(pose,people2[0],w,h);
    if(!body?.shirt || !ReviewTracking.sameSide(poses[0],pose,w,h,body.span))return;
    if(poses.length===2){
      if(!views.every(v=>ReviewTracking.agrees(poses,pose,w,h,v.body,body)) &&
          !ReviewTracking.sameSquat([...views,{pose,body}],w,h))return;
    }else if(!ReviewTracking.agrees([poses[0],pose],pose,w,h,views[0].body,body))return;
    if(!planted(pose,poses,w,h))return;
    return {person:people2[0],pose};
  }finally{frame.close();small.width=small.height=0;}
}
// An upright double estimate may request a NEW camera frame. Neither
// estimate can advance the counter, confirm a person or provide a cue.
function closePair(data,poses,people,w,h){
  if(!data.canRefresh || !liveCoach.returning() || !canRecheck(data) || prior.run<6 || prior.bent ||
     poses.length!==2 || prior.w!==w || prior.h!==h ||
     !OutfitMatcher.reconsider(data.check,people,poses,w/h)?.flip ||
     people.some(p=>OutfitMatcher.match(data.check,[p])!==0))return false;
  const [a,b]=poses;
  const strong=(p,t)=>p && p.visibility>=t && (p.presence??1)>=t;
  const distance=(p,q)=>Math.hypot((p.x-q.x)*w,(p.y-q.y)*h);
  const span=Math.min(...poses.map((p,i)=>ReviewTracking.body(p,people[i],w,h)?.span));
  if(!(span>=24) || !poses.every(p=>ReviewTracking.sameSide(prior.pose,p,w,h,span)))return false;
  for(const i of [11,12,23,24,25,26,27,28]){
    const floor=i<=24 ? .8 : .5;
    if(!strong(a[i],floor) || !strong(b[i],floor) || distance(a[i],b[i])>.085*span)return false;
    if(i>=27 && (!strong(prior.pose[i],.5) ||
        Math.max(distance(a[i],prior.pose[i]),distance(b[i],prior.pose[i]))>.09*span))return false;
  }
  for(const i of [13,14,15,16]){
    if(strong(a[i],.6) && strong(b[i],.6) && distance(a[i],b[i])>(i<=14 ? .30 : .17)*span)return false;
  }
  // Both estimates must share the same standing leg with the preceding
  // clean observation. Never grant a retry at the bottom or on a crossing.
  return [0,1].some(s=>[prior.pose,a,b].every(p=>{
    const [hip,knee,foot]=[23,25,27].map(i=>p[i+s]);
    return [hip,knee,foot].every(x=>strong(x,.7)) && hip.y<knee.y && knee.y<foot.y &&
      (foot.y-hip.y)*h>.86*(distance(hip,knee)+distance(knee,foot)) &&
      distance(foot,prior.pose[27+s])<.075*span;
  }));
}
function sameReturn(pose,person,pair,w,h){
  const body=ReviewTracking.body(pose,person,w,h);
  return body && pair.every(p=>ReviewTracking.sameSide(p,pose,w,h,body.span) &&
    [27,28].every(i=>p[i].visibility>=.5 && pose[i].visibility>=.5 &&
      (pose[i].presence??1)>=.5 &&
      Math.hypot((p[i].x-pose[i].x)*w,(p[i].y-pose[i].y)*h)<.09*body.span));
}
const legPose=p=>p.map((v,i)=>[11,12,23,24,25,26,27,28].includes(i)?v:null);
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
    const [a,b,c]=data.opening, port=ports[0];
    try{
      const first=openingMatch(a,data.check);
      const second=first && openingMatch(b,data.check);
      const third=c && second && openingMatch(c,data.check);
      port.postMessage(first && second && (!c || third) ? {first,second,third} : null);
    }catch{port.postMessage(null);}
    finally{a.close();b.close();c?.close();port.close();}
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
    const connected=data.coach && prior && prior.token===data.coach.token &&
      prior.kind===data.coach.kind && data.clock>prior.at && data.clock-prior.at<=.21;
    // Decide before looking at this frame. Never change orientations
    // to look for a more convenient person after seeing multiple people.
    const reflected=connected && !prior.pending && data.allowRetry && prior.bent && typeof surface.transferToImageBitmap==='function';
    const measure=data.timed || data.verifyPreview;
    const started=measure ? performance.now() : 0;
    const landmarks=reflected ? reflectedView(image).poses.map(ReviewTracking.unflip) : detector.detect(image).landmarks;
    context.drawImage(image,0,0);
    const pixels=context.getImageData(0,0,image.width,image.height);
    let people=OutfitMatcher.people(pixels,landmarks);
    if(data.check){
      let match=OutfitMatcher.match(data.check,people),points=landmarks;
      const pending=prior?.pending;
      if(pending || data.refresh){
        // The 210 ms bound runs from the previous clean sample, not
        // the discarded frame. No mirror, second retry or synthetic hold.
        if(!pending || !data.refresh || !connected || !(data.clock>pending.at) ||
           image.width!==prior.w || image.height!==prior.h ||
           landmarks.length!==1 || match!==0 ||
           !sameReturn(landmarks[0],people[0],pending.pair,image.width,image.height)){
          prior=null;liveCoach.reset();
          self.postMessage({match:null,count:landmarks.length,coach:null});return;
        }
      }else if(match==null && closePair(data,landmarks,people,image.width,image.height)){
        prior.pending={at:data.clock,pair:landmarks.map(legPose)};
        self.postMessage({match:null,count:2,refresh:true,coach:null});return;
      }
      let secondary;
      const mirror=()=>secondary??=reflectedView(image,true);
      const review={solo:false};
      let verified=match==null && verifySquat(image,data,people,landmarks,pixels,mirror,review);
      if(verified){people=[verified.person];points=[verified.pose];match=0;}
      let retry=null;
      if(!reflected && data.allowRetry && match==null){
        const evidence=OutfitMatcher.reconsider(data.check,people,landmarks,image.width/image.height);
        if(evidence && !evidence.flip)retry=evidence.box;
        if(evidence && (evidence.flip || review.solo) && typeof surface.transferToImageBitmap==='function'){
          // Recheck the same pixels mirrored. Do not choose either original
          // skeleton just because the two boxes overlap.
          const flipped=mirror();
          if(OutfitMatcher.verifyFlip(data.check,flipped.people,evidence.box)){
            verified=review.solo && verifyReturn(data,landmarks,people,flipped.poses,pixels);
            if(verified){people=[verified.person];points=[verified.pose];match=0;retry=null;}
            else retry=evidence.box;
          }
        }
      }
      let coach=null;
      if(data.coach && match===0 && people.length===1 && points.length===1 && !retry){
        prior={kind:data.coach.kind,
          checkedAt:verified ? (prior.run>=3 ? data.clock : null)
            : connected && prior.run===0 ? prior.checkedAt : null,
          bent:data.coach.kind==='squat' && ReviewTracking.facingLeft(points[0],image.width,image.height),
          pose:legPose(points[0]),w:image.width,h:image.height,
          at:data.clock,token:data.coach.token,run:verified || pending?0:connected?prior.run+1:1};
        coach=liveCoach.observe(data.coach,data.clock,points[0],image.width,image.height);
      }else {prior=null;liveCoach.reset();}
      // Include the readback and outfit match on this same image. On CPU
      // WebViews the canvas copy can finish well after the pose detector.
      // Exclude both queueing delays and the trip back to the main thread.
      const inferenceMs=measure ? performance.now()-started : null;
      self.postMessage({match: match==null ? null : people[match].box, count:people.length, retry,coach,
        inferenceMs,solo:landmarks.length===1 && people.length===1,crowded:landmarks.length>1,returning:liveCoach.returning()});
    } else {
      prior=null;liveCoach.reset();
      // Show numbered candidates on the frozen frame. No face coordinates
      // or skeleton data ever leave this worker.
      self.postMessage({solo:landmarks.length===1 && people.length===1,options:people.map((person,i)=>({
        box:person.box, cue:OutfitMatcher.reference(people,i)
      }))});
    }
  } catch {
    prior=null;liveCoach.reset();
    self.postMessage({failed:true});
  } finally {
    if(image) { image.close(); context?.clearRect(0,0,surface.width,surface.height); }
  }
};

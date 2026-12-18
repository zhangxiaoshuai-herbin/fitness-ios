'use strict';
importScripts('./pose-model.js','./rep-cycles.js','./review-tracking.js');

let frame, ctx, preview, follow, reps;
function observe(image,time) {
  const w=image.width,h=image.height;
  if (!frame) {
    frame=new OffscreenCanvas(w,h);
    ctx=frame.getContext('2d',{willReadFrequently:true});
  }
  if (frame.width!==w || frame.height!==h) throw new Error('录像尺寸改变');
  ctx.drawImage(image,0,0);
  const poses=detector.detect(image).landmarks;
  const people=OutfitMatcher.people(ctx.getImageData(0,0,w,h),poses);
  const bodies=poses.map((pose,i)=>ReviewTracking.body(pose,people[i],w,h));
  // The user only sees boxes. No face points are needed for confirmation.
  for (const pose of poses) pose.fill(null,0,11);
  return {poses,bodies,w,h,time};
}
function recheck(image,observation){
  const {w,h,bodies,poses}=observation;
  const width=Math.round(w*.87),height=Math.round(h*.87);
  const small=new OffscreenCanvas(width,height);
  const c=small.getContext('2d',{willReadFrequently:true});
  c.drawImage(image,0,0,width,height);
  const sample=small.transferToImageBitmap();
  try {
    const found=detector.detect(sample).landmarks;
    if(found.length!==1)return null;
    c.drawImage(sample,0,0);
    const [person]=OutfitMatcher.people(c.getImageData(0,0,width,height),found);
    const points=found[0].fill(null,0,11);
    const p=ReviewTracking.body(points,person,w,h);
    if(!bodies.every(b=>ReviewTracking.agrees(poses,points,w,h,b,p)))return null;
    return {p,points};
  } finally {sample.close();small.width=small.height=0;}
}
// Re-run the model on two views of this exact timestamp. Map each
// landmark back to the original image before comparing it or counting.
function inspectLane(image,raw,region,scale){
  const {w,h}=raw;
  const width=Math.round(region.width*scale), height=Math.round(h*scale);
  const crop=new OffscreenCanvas(width,height);
  const c=crop.getContext('2d',{alpha:false,willReadFrequently:true});
  c.drawImage(image,region.left,0,region.width,h,0,0,width,height);
  const sample=crop.transferToImageBitmap();
  try {
    const found=detector.detect(sample).landmarks;
    if(found.length!==1)return null;
    const pose=found[0].map((p,i)=>i<11?null:{...p,x:(region.left+p.x*region.width)/w});
    const [person]=OutfitMatcher.people(ctx.getImageData(0,0,w,h),[pose]);
    const body=ReviewTracking.body(pose,person,w,h);
    return body?{body,pose}:null;
  } finally {sample.close();crop.width=crop.height=0;}
}
function recoverLane(image,raw,region){
  const a=inspectLane(image,raw,region,1);
  if(!a)return false;
  const b=inspectLane(image,raw,region,.83);
  if(!b || !follow.corroborated(a.body,b.body) ||
      !ReviewTracking.sameSide(a.pose,b.pose,raw.w,raw.h,a.body.span))return false;
  raw.bodies.push(a.body);
  raw.poses.push(a.pose);
  return true;
}
async function run({type,image,time,index,kind,retryLast}) {
  // Re-encoded video can produce a second low-confidence torso at the
  // bottom of a squat. Keep the live preview's separate sensitivity.
  if (type==='init') {await prepare(0.5);return {ready:true};}
  if (type==='preview') {
    preview=observe(image,time);
    const {bodies}=preview;
    return {options:bodies.map((p,i)=>({box:p?.box,selectable:ReviewTracking.selectable(bodies,i)}))};
  }
  if (type==='select') {
    const {bodies,time:at,poses,w,h}=preview;
    follow=ReviewTracking.create(bodies,index,at);
    reps=RepCycles.create(kind);
    reps.add(at,poses[index],w,h);
    preview=null;
    return {ok:true};
  }
  if (type==='sample') {
    const raw=observe(image,time);
    const {bodies,poses,w,h}=raw;
    const region=follow.lane(bodies,time,w);
    if(region && !recoverLane(image,raw,region) && !retryLast)return {retry:true};
    // A lone detector miss can be re-sampled within the existing 210 ms
    // budget. Never adopt the unmatched skeleton or relax the next match.
    if(!retryLast && follow.missed(bodies,time))return {retry:true};
    const verdict=follow.next(bodies,time);
    if(verdict.retry && retryLast){
      const checked=recheck(image,raw);
      if(!checked)return verdict;
      const single=follow.next([checked.p],time);
      if(single.index!==0)return single;
      reps.add(time,checked.points,w,h);
      return {ok:true};
    }
    if (!Number.isInteger(verdict.index)) return verdict;
    reps.add(time,poses[verdict.index],w,h);
    return {ok:true};
  }
  if (type==='finish') return reps.finish(true);
  throw new Error('未知请求');
}
self.onmessage=async ({data})=>{
  try {self.postMessage(await run(data));}
  catch {self.postMessage({failed:true});}
  finally {
    data.image?.close();
    if (frame) ctx.clearRect(0,0,frame.width,frame.height);
  }
};

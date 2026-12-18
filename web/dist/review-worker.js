'use strict';
importScripts('./pose-model.js','./rep-cycles.js','./review-tracking.js');

let frame, ctx, preview, follow, reps;
let nativePort;
async function detect(image,pixels) {
  if (nativePort) {
    // The worker retains the original pixels for the clothing check.
    // Android receives an independent RGBA buffer, with a 12-byte header.
    const packet=new ArrayBuffer(12+pixels.data.length);
    const header=new DataView(packet);
    header.setInt32(4,pixels.width,true);
    header.setInt32(8,pixels.height,true);
    new Uint8Array(packet,12).set(pixels.data);
    const result=await new Promise(resolve=>{
      const timeout=setTimeout(()=>resolve(null),4500);
      nativePort.onmessage=({data})=>{clearTimeout(timeout);resolve(data);};
      nativePort.postMessage(packet,[packet]);
    });
    if (Array.isArray(result) && result.length<=5 &&
        result.every(list=>Array.isArray(list) && list.length===88 && list.every(Number.isFinite))) {
      return result.map(list=>{
        const pose=Array(33).fill(null);
        for(let i=0;i<88;i+=4)pose[11+i/4]={
          x:list[i],y:list[i+1],visibility:list[i+2],presence:list[i+3]
        };
        return pose;
      });
    }
    nativePort.close();nativePort=null;
    await prepare(0.5);
  }
  return detector.detect(image).landmarks;
}
async function observe(image,time) {
  const w=image.width,h=image.height;
  if (!frame) {
    frame=new OffscreenCanvas(w,h);
    ctx=frame.getContext('2d',{willReadFrequently:true});
  }
  if (frame.width!==w || frame.height!==h) throw new Error('录像尺寸改变');
  ctx.drawImage(image,0,0);
  const pixels=ctx.getImageData(0,0,w,h);
  const poses=await detect(image,pixels);
  const people=OutfitMatcher.people(pixels,poses);
  const bodies=poses.map((pose,i)=>ReviewTracking.body(pose,people[i],w,h));
  // The user only sees boxes. No face points are needed for confirmation.
  for (const pose of poses) pose.fill(null,0,11);
  return {poses,bodies,w,h,time};
}
async function recheck(image,observation){
  const {w,h,bodies,poses}=observation;
  const width=Math.round(w*.87),height=Math.round(h*.87);
  const small=new OffscreenCanvas(width,height);
  const c=small.getContext('2d',{willReadFrequently:true});
  c.drawImage(image,0,0,width,height);
  const sample=small.transferToImageBitmap();
  try {
    c.drawImage(sample,0,0);
    const pixels=c.getImageData(0,0,width,height);
    const found=await detect(sample,pixels);
    if(found.length!==1)return null;
    const [person]=OutfitMatcher.people(pixels,found);
    const points=found[0].fill(null,0,11);
    const p=ReviewTracking.body(points,person,w,h);
    if(!bodies.every(b=>ReviewTracking.agrees(poses,points,w,h,b,p)))return null;
    return {p,points};
  } finally {sample.close();small.width=small.height=0;}
}
async function run({type,image,time,index,kind,retryLast}) {
  // Re-encoded video can produce a second low-confidence torso at the
  // bottom of a squat. Keep the live preview's separate sensitivity.
  if (type==='init') {if(!nativePort)await prepare(0.5);return {ready:true};}
  if (type==='preview') {
    preview=await observe(image,time);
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
    const raw=await observe(image,time);
    const {bodies,poses,w,h}=raw;
    // A lone detector miss can be re-sampled within the existing 210 ms
    // budget. Never adopt the unmatched skeleton or relax the next match.
    if(!retryLast && follow.missed(bodies,time))return {retry:true};
    const verdict=follow.next(bodies,time);
    if(verdict.retry && retryLast){
      const checked=await recheck(image,raw);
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
self.onmessage=async ({data,ports})=>{
  if(data.type==='init')nativePort=ports?.[0];
  try {self.postMessage(await run(data));}
  catch {self.postMessage({failed:true});}
  finally {
    data.image?.close();
    if (frame) ctx.clearRect(0,0,frame.width,frame.height);
  }
};

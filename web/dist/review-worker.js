'use strict';
importScripts('./pose-model.js','./rep-cycles.js','./review-tracking.js');

let frame, ctx, preview, follow, reps, squat, soloSamples, stance;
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
    if(self.trace)self.trace.push(['scales',found.length,soloSamples,stance?.length]);
    // Only recheck an isolated, persistent double detection. A third
    // detection, a disagreement with a single detection, or a bystander
    // in recent frames must never be resolved by mirroring.
    if(found.length===2 && squat && soloSamples>=3) {
      const pixels=ctx.getImageData(0,0,w,h);
      const people=OutfitMatcher.people(pixels,found);
      const views=bodies.map((body,i)=>({body,pose:poses[i]}));
      for(const [i,pose] of found.entries()){
        pose.fill(null,0,11);
        views.push({body:ReviewTracking.body(pose,people[i],w,h),pose});
      }
      const primary=ReviewTracking.sameSquat(views,w,h)?views:
        stance && ReviewTracking.nestedSquat(views,stance,w,h);
      if(self.trace)self.trace.push(['primary',primary?.length,stance?.length,views.map(p=>p.body)]);
      if(!primary)return null;
      const region={left:0,width:w};
      const a=inspectLane(image,observation,region,.87,true);
      if(!a)return null;
      const b=inspectLane(image,observation,region,.72,true);
      if(self.trace && b)self.trace.push(['mirrors',follow.corroborated(a.body,b.body),ReviewTracking.sameSide(a.pose,b.pose,w,h,a.body.span),ReviewTracking.sameSquat([...primary,a,b],w,h)]);
      if(!b || !follow.corroborated(a.body,b.body) ||
          !ReviewTracking.sameSide(a.pose,b.pose,w,h,a.body.span) ||
          !ReviewTracking.sameSquat([...primary,a,b],w,h))return null;
      return {p:a.body,points:a.pose};
    }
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
function inspectLane(image,raw,region,scale,mirror=false){
  const {w,h}=raw;
  const width=Math.round(region.width*scale), height=Math.round(h*scale);
  const crop=new OffscreenCanvas(width,height);
  const c=crop.getContext('2d',{alpha:false,willReadFrequently:true});
  if(mirror)c.setTransform(-1,0,0,1,width,0);
  c.drawImage(image,region.left,0,region.width,h,0,0,width,height);
  const sample=crop.transferToImageBitmap();
  try {
    const found=detector.detect(sample).landmarks;
    if(found.length!==1)return null;
    // Reflect the coordinates back and swap left/right anatomical labels
    // before sampling clothing or feeding either leg's repetition state.
    const pose=found[0].map((p,i)=>{
      if(i<11)return null;
      if(mirror)p=found[0][i%2?i+1:i-1];
      const x=mirror?1-p.x:p.x;
      return {...p,x:(region.left+x*region.width)/w};
    });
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
    squat=kind==='squat';
    soloSamples=bodies.length===1?1:0;
    stance=squat && bodies.length===1?[poses[index]]:null;
    reps=RepCycles.create(kind);
    reps.add(at,poses[index],w,h);
    preview=null;
    return {ok:true};
  }
  if (type==='sample') {
    const raw=observe(image,time);
    const {bodies,poses,w,h}=raw;
    // A bystander at any accepted observation disables the waist-box
    // exception for the remainder of the clip.
    if(bodies.length>2 || bodies.some(p=>!p))stance=null;
    const region=follow.lane(bodies,time,w);
    if(region && !recoverLane(image,raw,region) && !retryLast)return {retry:true};
    // A lone detector miss can be re-sampled within the existing 210 ms
    // budget. Never adopt the unmatched skeleton or relax the next match.
    if(!retryLast && follow.missed(bodies,time))return {retry:true};
    self.prior??=[];
    if(time>2.9 && time<4.3){
      self.prior.push(['previous',time,bodies,poses.map(p=>[11,12,23,24,25,26,27,28].map(j=>[+(p[j].x*w).toFixed(3),+(p[j].y*h).toFixed(3),+(p[j].visibility*100).toFixed(2)]))]);
    }
    if(time>3.4 && time<4.3) {
      const pixels=ctx.getImageData(0,0,w,h);
      const parts=[['stage',time,soloSamples,stance?.length],...self.prior];
      function dump(label,points){
        const people=OutfitMatcher.people(pixels,points);
        for(let i=0;i<points.length;i++){
          const b=ReviewTracking.body(points[i],people[i],w,h);
          const p=points[i];
          parts.push([label,i,b,[11,12,23,24,25,26,27,28].map(j=>[+(p[j].x*w).toFixed(3),+(p[j].y*h).toFixed(3),+(p[j].visibility*100).toFixed(2)])]);
        }
      }
      dump("raw",poses);
      if(bodies.length===2 && retryLast){
        for(const f of [.87,-.87,-.72,-1,.75,.95]){
          const crop=new OffscreenCanvas(Math.round(w*Math.abs(f)),Math.round(h*Math.abs(f)));
          const c=crop.getContext("2d",{willReadFrequently:true,alpha:false});
          if(f<0)c.setTransform(-1,0,0,1,crop.width,0);
          c.drawImage(image,0,0,crop.width,crop.height);
          const s=crop.transferToImageBitmap(),list=detector.detect(s).landmarks;
          s.close();
          dump(f,list.map(pose=>pose.map((p,i)=>{
            if(i<11)return null;
            if(f>0)return p;
            const q=pose[i%2?i+1:i-1];
            return {...q,x:1-q.x};
          })));
        }
        self.trace=parts;
      }
    }
    const verdict=follow.next(bodies,time);
    if(verdict.retry && retryLast){
      const checked=recheck(image,raw);
      if(!checked)return verdict;
      const single=follow.next([checked.p],time);
      if(single.index!==0)return single;
      soloSamples=0;
      if(stance)stance.length=0;
      reps.add(time,checked.points,w,h);
      return {ok:true};
    }
    if (!Number.isInteger(verdict.index)) return verdict;
    soloSamples=bodies.length===1?soloSamples+1:0;
    if(bodies.length!==1)stance=null;
    if(stance){
      stance.push(poses[verdict.index]);
      if(stance.length>3)stance.shift();
    }
    reps.add(time,poses[verdict.index],w,h);
    return {ok:true};
  }
  if (type==='finish') return reps.finish(true);
  throw new Error('未知请求');
}
self.onmessage=async ({data})=>{
  try {const result=await run(data);if(self.trace && (data.retryLast || result.stop || data.type==='finish'))result.trace=self.trace;self.postMessage(result);}
  catch {self.postMessage({failed:true});}
  finally {
    data.image?.close();
    if (frame) ctx.clearRect(0,0,frame.width,frame.height);
  }
};

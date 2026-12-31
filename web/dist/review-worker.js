'use strict';
importScripts('./pose-model.js','./rep-cycles.js','./review-tracking.js');

const reviewPeople=(pixels,poses)=>OutfitMatcher.people(pixels,poses,{review:true});
let frame, ctx, preview, follow, reps, squat, soloSamples, stance;
let accepted,held=false,resumed;
// A fully verified resume is a real picture. It can support one later
// check, only after another independently tracked solo picture. Never
// replace any of the three observations with a repeated timestamp.
function resumedStance(raw,stamp){
  if(!resumed || !accepted || !stamp || !squat || !stance?.length ||
     soloSamples<1 || soloSamples>2 || !resumed.history ||
     raw.bodies.length!==2 || !raw.bodies.every(p=>p?.shirt) ||
     accepted.pts<=resumed.pts || stamp.pts<=accepted.pts ||
     stamp.pts-resumed.pts>.70 || stamp.pts<accepted.pts+accepted.duration-.002 ||
     !(stamp.duration>0 && stamp.duration<=.70))return null;
  const history=[...resumed.history,...stance].slice(-3);
  if(history.length!==3)return null;
  const strong=p=>p && p.visibility>=.6 && (p.presence??1)>=.6;
  const {w,h}=raw;
  return [27,28].some(i=>{
    const foot=history[0][i];
    return strong(foot) && [...history,...raw.poses].every(p=>strong(p[i]) &&
      Math.hypot((p[i].x-foot.x)*w,(p[i].y-foot.y)*h)<.055*Math.min(w,h));
  }) ? history : null;
}
function remember(stamp,pose){
  accepted=stamp?{...stamp,pose}:null;
  held=false;
}
function planted(a,b,w,h){
  const strong=p=>p && p.visibility>=.6 && (p.presence??1)>=.6;
  return [27,28].some(i=>strong(a[i]) && strong(b[i]) &&
    Math.hypot((a[i].x-b[i].x)*w,(a[i].y-b[i].y)*h)<.055*Math.min(w,h));
}
// The model runs in IMAGE mode. Only the stateless landmarks may be
// computed ahead. Never send face landmarks or use another frame's result.
function landmarks(image){
  const poses=detector.detect(image).landmarks;
  for(const pose of poses)pose.fill(null,0,11);
  return poses;
}
// A hand near a cable can be lost to pixel rounding. Recheck that
// exact image with a horizontal margin. Never replace the torso used for
// identity or combine arm joints from opposite sides or timestamps.
function recoverGrip(image,poses,sourceHeight){
  if(poses.length!==1)return;
  const [base]=poses,w=image.width,h=image.height;
  const clear=p=>p && p.visibility>=.6 && (p.presence??1)>=.6 &&
    p.x>=0 && p.x<=1 && p.y>=0 && p.y*h<sourceHeight;
  const sides=[0,1];
  const arm=(p,i)=>{
    if(![11,13,15].every(k=>clear(p[k+i])))return false;
    const length=k=>Math.hypot((p[k+i].x-p[k+2+i].x)*w,(p[k+i].y-p[k+2+i].y)*h);
    return length(11)+length(13)>=.18*Math.min(w,h);
  };
  if(sides.some(i=>arm(base,i)))return;
  const candidates=sides.filter(i=>clear(base[11+i]) && base[13+i]?.visibility>=.32 &&
    base[15+i]?.visibility>=.25 && base[23+i]?.visibility>=.6);
  if(!candidates.length)return;
  const dx=Math.max(1,Math.round(w*.025));
  const view=new OffscreenCanvas(w,h);
  const g=view.getContext('2d',{alpha:false,willReadFrequently:true});
  try{
    for(const shift of [dx,-dx]){
      g.fillStyle='#000';g.fillRect(0,0,w,h);g.drawImage(image,shift,0);
      const sample=view.transferToImageBitmap();
      let found;
      try{found=landmarks(sample);}finally{sample.close();}
      if(found.length!==1)return;
      const fresh=found[0].map(p=>p && ({...p,x:p.x-shift/w}));
      const distance=i=>Math.hypot((base[i].x-fresh[i].x)*w,(base[i].y-fresh[i].y)*h);
      for(const i of candidates){
        if(!arm(fresh,i) || !(fresh[23+i]?.visibility>=.6))continue;
        const span=Math.hypot((base[23+i].x-base[11+i].x)*w,(base[23+i].y-base[11+i].y)*h);
        if(!(span>=16 && distance(11+i)<.23*span && distance(23+i)<.35*span &&
            distance(13+i)<.36*span && distance(15+i)<.46*span))continue;
        base[13+i]=fresh[13+i];base[15+i]=fresh[15+i];
        return;
      }
    }
  }finally{view.width=view.height=0;}
}
function observe(image,time,prepared,sourceHeight=image.height,pull=false) {
  const w=image.width,h=image.height;
  if (!frame) {
    frame=new OffscreenCanvas(w,h);
    ctx=frame.getContext('2d',{willReadFrequently:true});
  }
  if (frame.width!==w || frame.height!==h) throw new Error('录像尺寸改变');
  ctx.drawImage(image,0,0);
  const poses=prepared?.time===time && prepared.w===w && prepared.h===h &&
    Array.isArray(prepared.poses)?prepared.poses:landmarks(image);
  if(pull)recoverGrip(image,poses,sourceHeight);
  if (sourceHeight<h) for(const pose of poses)for(let i=11;i<=16;i++){
    if(pose[i]?.y*h>=sourceHeight)pose[i]=null;
  }
  const pixels=ctx.getImageData(0,0,w,h);
  const people=reviewPeople(pixels,poses);
  const bodies=poses.map((pose,i)=>ReviewTracking.body(pose,people[i],w,h));
  return {poses,bodies,w,h,time,pixels};
}
function pairAtScale(image,raw,scale){
  const {w,h,pixels}=raw;
  const canvas=new OffscreenCanvas(Math.round(w*scale),Math.round(h*scale));
  const g=canvas.getContext('2d',{alpha:false,willReadFrequently:true});
  g.drawImage(image,0,0,canvas.width,canvas.height);
  const sample=canvas.transferToImageBitmap();
  try{
    const poses=landmarks(sample);
    if(poses.length!==2)return null;
    const people=reviewPeople(pixels,poses);
    return poses.map((pose,i)=>({pose,body:ReviewTracking.body(pose,people[i],w,h)}));
  }finally{sample.close();canvas.width=canvas.height=0;}
}
function recheck(image,observation,resuming=false,scale=.87){
  const {w,h,bodies,poses}=observation;
  const width=Math.round(w*scale),height=Math.round(h*scale);
  const small=new OffscreenCanvas(width,height);
  const c=small.getContext('2d',{willReadFrequently:true});
  c.drawImage(image,0,0,width,height);
  const sample=small.transferToImageBitmap();
  try {
    const found=detector.detect(sample).landmarks;
    observation.reason='scaled-'+found.length;
    // A merged detection must match BOTH original candidates, followed
    // by a new pair at another scale and both independent mirror checks.
    if(resuming && found.length===1 && scale===.87){
      const [person]=reviewPeople(ctx.getImageData(0,0,w,h),found);
      const single=found[0].fill(null,0,11);
      const one=ReviewTracking.body(single,person,w,h);
      observation.reason='scaled-agreement';
      if(!one?.shirt)return null;
      const exact=bodies.every(b=>ReviewTracking.agrees(poses,single,w,h,b,one));
      // A truncated waist box cannot agree at the shoulders. It must
      // independently pass the full two-pair, two-mirror stance check
      // below. A solo detection by itself never resolves that ambiguity.
      const checked=recheck(image,observation,true,.96);
      if(!checked)return null;
      if(!exact){
        observation.reason='primary-agreement';
        if(!checked.primary || !ReviewTracking.sameSquat(
            [...checked.primary,{pose:single,body:one},{pose:checked.points,body:checked.p}],w,h))return null;
      }
      observation.reason='scaled-side';
      if(!follow.corroborated(one,checked.p) || !ReviewTracking.sameSide(single,checked.points,w,h,one.span))return null;
      return checked;
    }
    // Only recheck an isolated, persistent double detection. A third
    // detection, a disagreement with a single detection, or a bystander
    // in recent frames must never be resolved by mirroring.
    if(found.length===2 && squat && (soloSamples>=3 || observation.resumedStance)) {
      const history=observation.resumedStance||stance;
      const pixels=ctx.getImageData(0,0,w,h);
      const people=reviewPeople(pixels,found);
      const views=bodies.map((body,i)=>({body,pose:poses[i]}));
      for(const [i,pose] of found.entries()){
        pose.fill(null,0,11);
        views.push({body:ReviewTracking.body(pose,people[i],w,h),pose});
      }
      observation.reason="geometry";
      const duplicate=ReviewTracking.sameSquat(views,w,h);
      if(!duplicate && (history?.length!==3 || !ReviewTracking.waistPair(views,w,h)))return null;
      observation.reason="mirror";
      const region={left:0,width:w};
      const a=inspectLane(image,observation,region,.87,true);
      if(!a)return null;
      const b=inspectLane(image,observation,region,.72,true);
      if(!b || !follow.corroborated(a.body,b.body) ||
          !ReviewTracking.sameSide(a.pose,b.pose,w,h,a.body.span))return null;
      observation.reason="stance-agreement";
      const primary=duplicate?views:
        ReviewTracking.nestedSquat(views,history,w,h) ||
        ReviewTracking.nestedSquat(views,history,w,h,[a,b]) ||
        (observation.continuous && ReviewTracking.repeatedWaist(
          views,history,w,h,[a,b],()=>pairAtScale(image,observation,.96))) ||
        (observation.resumedStance && ReviewTracking.stillSquat(
          views,history,w,h,[a,b],accepted,pixels));
      if(!primary || !ReviewTracking.sameSquat([...primary,a,b],w,h))return null;
      return {p:a.body,points:a.pose,primary};
    }
    // After a hold require two independently mirrored views. A single
    // downscaled detection cannot establish absence of a second person.
    if(resuming || found.length!==1)return null;
    c.drawImage(sample,0,0);
    const [person]=reviewPeople(c.getImageData(0,0,width,height),found);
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
    const [person]=reviewPeople(ctx.getImageData(0,0,w,h),[pose]);
    const body=ReviewTracking.body(pose,person,w,h);
    return body?{body,pose}:null;
  } finally {sample.close();crop.width=crop.height=0;}
}
// Never skip the disputed timestamp. The original full-size skeleton and
// three independent full-frame detections must all describe the same lift.
function resolveThigh(image,raw,stamp){
  if(!squat || !stance || soloSamples<3 || held || !stamp || !accepted ||
      !(stamp.duration>0 && stamp.duration<=.21 && accepted.duration>0 && accepted.duration<=.21) ||
      stamp.pts<=accepted.pts || stamp.pts-accepted.pts>.21 ||
      stamp.pts<accepted.pts+accepted.duration-.002)return null;
  const main=ReviewTracking.thighCandidate(raw,stance,accepted);
  if(!main)return null;
  const region={left:0,width:raw.w},views=[main];
  for(const [scale,mirror] of [[.96,false],[.87,true],[.72,true]]){
    const view=inspectLane(image,raw,region,scale,mirror);
    if(!view || !follow.corroborated(main.body,view.body) ||
        !ReviewTracking.sameSide(main.pose,view.pose,raw.w,raw.h,main.body.span))return null;
    views.push(view);
  }
  return ReviewTracking.sameSquat(views,raw.w,raw.h)?main:null;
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
async function run({type,image,time,index,kind,retryLast,stamp,prepared,sourceHeight}) {
  // Re-encoded video can produce a second low-confidence torso at the
  // bottom of a squat. Keep the live preview's separate sensitivity.
  if (type==='init') {await prepare(0.5);return {ready:true};}
  if (type==='infer')return {time,w:image.width,h:image.height,poses:landmarks(image)};
  if (type==='preview') {
    preview=observe(image,time,null,sourceHeight,kind==='pulldown');
    const {bodies}=preview;
    return {options:bodies.map((p,i)=>({box:p?.box,selectable:ReviewTracking.selectable(bodies,i)}))};
  }
  if (type==='select') {
    const {bodies,time:at,poses,w,h}=preview;
    follow=ReviewTracking.create(bodies,index,at);
    squat=kind==='squat';
    soloSamples=bodies.length===1?1:0;
    stance=squat && bodies.length===1?[poses[index]]:null;
    resumed=null;remember(null);
    reps=RepCycles.create(kind);
    reps.add(at,poses[index],w,h);
    preview=null;
    return {ok:true};
  }
  if (type==='sample') {
    const gap={stop:'这段录像有停顿，无法确认还是同一个人。请回看中断处。'};
    if(stamp){
      if(!Number.isFinite(stamp.pts) || stamp.pts<0 || stamp.pts>time+.013 ||
          time-stamp.pts>.70 || (accepted && stamp.pts<accepted.pts))return gap;
      if(accepted && stamp.pts===accepted.pts){
        if(!Number.isFinite(accepted.duration) || accepted.duration<=0 ||
            accepted.duration>.70 || time>accepted.pts+accepted.duration+.002 ||
            !follow.hold(time) || !reps.hold(time))return gap;
        held=true;
        return {ok:true,held:true};
      }
    }
    const raw=observe(image,time,prepared,sourceHeight,kind==='pulldown');
    const {bodies,poses,w,h}=raw;
    if(held){
      // Never bridge a cut, a crossing or an unverified player seek. A
      // longer held frame needs the same planted foot in the next picture.
      if(!stamp || stamp.pts-accepted.pts>.70 ||
          stamp.pts<accepted.pts+accepted.duration-.002)return {...gap,reason:'clock'};
      if(squat && bodies.length===2 && soloSamples>=3 && stance?.length===3 &&
          bodies.every(b=>b?.shirt) && poses.every(p=>planted(accepted.pose,p,w,h))){
        // Resolve a double detection only on this exact picture. A later
        // image of a solo lifter would not exclude somebody crossing here.
        if(!follow.next(bodies,time).retry)return {...gap,reason:'ambiguous'};
        const checked=recheck(image,raw,true);
        if(!checked || !planted(accepted.pose,checked.points,w,h))return {...gap,reason:raw.reason||'views'};
        const single=follow.next([checked.p],time);
        if(single.index!==0)return single;
        resumed={pts:stamp.pts,history:[...stance.slice(-2),checked.points]};
        soloSamples=0;stance.length=0;
        remember(stamp,checked.points);
        reps.add(time,checked.points,w,h);
        return {ok:true,verifiedResume:true};
      }
      if(bodies.length!==1 || !bodies[0]?.shirt)return {...gap,reason:'people',detected:bodies.length};
      if(stamp.pts-accepted.pts>.21 && !planted(accepted.pose,poses[0],w,h))
        return {...gap,reason:'stance'};
    }
    if(bodies.length===2){
      const main=resolveThigh(image,raw,stamp);
      if(main){
        const match=follow.next([main.body],time);
        if(match.index!==0)return match;
        soloSamples=0;stance.length=0;resumed=null;
        remember(stamp,main.pose);
        reps.add(time,main.pose,w,h);
        return {ok:true};
      }
    }
    // A bystander at any accepted observation disables the waist-box
    // exception for the remainder of the clip.
    if(bodies.length>2 || bodies.some(p=>!p))stance=null;
    const region=kind!=='pulldown' && follow.lane(bodies,time,w);
    if(region && !recoverLane(image,raw,region) && !retryLast)return {retry:true};
    // A lone detector miss can be re-sampled within the existing 210 ms
    // budget. Never adopt the unmatched skeleton or relax the next match.
    if(!retryLast && follow.missed(bodies,time))return {retry:true};
    const verdict=follow.next(bodies,time);
    if(kind==='pulldown' && verdict.retry && retryLast)
      return {stop:'人物重叠了，没能确认是同一个人。请回看中断处。'};
    if(verdict.retry && retryLast){
      raw.resumedStance=resumedStance(raw,stamp);
      if(raw.resumedStance && (!(accepted.duration>0 && accepted.duration<=.21) ||
          stamp.pts-accepted.pts>.21))raw.resumedStance=null;
      if(resumed && !raw.resumedStance)return {...verdict,reason:'recent-stance',detected:soloSamples};
      raw.continuous=squat && !held && !resumed && stance?.length===3 && soloSamples>=3 &&
        accepted?.pose===stance[2] && stamp && stamp.duration>0 && stamp.duration<=.21 &&
        accepted.duration>0 && accepted.duration<=.21 && stamp.pts>accepted.pts &&
        stamp.pts>=accepted.pts+accepted.duration-.002 && stamp.pts-accepted.pts<=.21;
      const checked=recheck(image,raw,!!raw.resumedStance);
      if(!checked || (raw.resumedStance && !planted(accepted.pose,checked.points,w,h)))
        return {...verdict,reason:raw.reason||'recheck',detected:[soloSamples,!!raw.resumedStance]};
      resumed=null;
      const single=follow.next([checked.p],time);
      if(single.index!==0)return single;
      soloSamples=0;
      if(stance)stance.length=0;
      remember(stamp,checked.points);
      reps.add(time,checked.points,w,h);
      return {ok:true};
    }
    if (!Number.isInteger(verdict.index)) return verdict;
    soloSamples=bodies.length===1?soloSamples+1:0;
    if(bodies.length!==1)stance=null;
    if(!stance || !stamp || soloSamples>=3)resumed=null;
    if(stance){
      stance.push(poses[verdict.index]);
      if(stance.length>3)stance.shift();
    }
    remember(stamp,poses[verdict.index]);
    if(accepted && stance && (resumed || stance.length===3) && bodies.length===1 && bodies[0]?.shirt){
      accepted.body=bodies[0];
      accepted.grid=ReviewTracking.stanceGrid(raw.pixels,bodies[0]);
    }
    reps.add(time,poses[verdict.index],w,h);
    return {ok:true};
  }
  if (type==='finish') return reps.finish(true);
  throw new Error('未知请求');
}
// Wide seated shots often end at the thighs. Give the pose detector
// space below the seat. Use one fixed central lane for the entire take,
// never chase the nearest person. Map the picker back to the source.
let barReview;
async function analyze(data){
  if(data.kind==='bench'){
    if(data.type==='init'){
      importScripts('./bench-track.js');
      barReview=BenchTrack.session();
      return {ready:true};
    }
    return barReview(data);
  }
  const src=data.image;
  if(data.kind!=='pulldown' || !src || src.width<=src.height)return run(data);
  const h=Math.round(src.height*7/6),w=Math.min(h,src.width);
  const offset=Math.floor((src.width-w)/2);
  const view=new OffscreenCanvas(w,h);
  const g=view.getContext('2d',{alpha:false,willReadFrequently:true});
  g.drawImage(src,-offset,0);
  const image=view.transferToImageBitmap();
  try{
    const result=await run({...data,image,sourceHeight:src.height});
    if(result.options)for(const option of result.options){
      const b=option.box;
      if(!b)continue;
      const y=b.y*h/src.height;
      option.box={x:(offset+b.x*w)/src.width,y,width:b.width*w/src.width,
        height:Math.min(1-y,b.height*h/src.height)};
      if(!(option.box.height>0))option.selectable=false;
    }
    return result;
  }finally{image.close();view.width=view.height=0;}
}
self.onmessage=async ({data})=>{
  try {self.postMessage(await analyze(data));}
  catch {self.postMessage({failed:true});}
  finally {
    data.image?.close();
    if (frame) ctx.clearRect(0,0,frame.width,frame.height);
  }
};

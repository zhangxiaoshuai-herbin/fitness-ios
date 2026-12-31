'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
require('../dist/review-tracking.js');
const {create,selectable,body}=globalThis.ReviewTracking;
const torso=(x=100,y=100,shirt=[140,155,85])=>({x,y,dx:0,dy:60,span:60,shirt,
  box:{x:(x-15)/400,y:(y-35)/300,width:30/400,height:70/300}});
test('explicit left choice survives changing detection order and clothes shared with another lane',()=>{
  const a=torso(),b=torso(280);
  const track=create([a,b],0,4);
  assert.equal(track.next([b,a],4.125).index,1);
  assert.equal(track.next([a,b],4.25).index,0);
  assert.ok(track.next([b],4.375).stop);
  assert.ok(track.next([a,b],4.5).stop);
});
test('invalid start, bystander joining and disappearance around the selected athlete stop tracking',()=>{
  assert.equal(selectable([torso(),torso(103)],0),false);
  assert.throws(()=>create([torso(),null],0,0));
  const track=create([torso(),torso(166)],0,0);
  assert.equal(track.next([torso(107)],.125).index,0);
  assert.ok(track.next([torso(125)],.25).stop);
  assert.ok(create([torso()],0,0).next([torso(),torso(132)],.125).stop);
});
test('duplicate skeletons cannot count as a new observation or bridge a tracking gap',()=>{
  const track=create([torso()],0,0);
  assert.deepEqual(track.next([torso(),torso(102)],.125),{retry:true});
  assert.equal(track.next([torso(105)],.166).index,0);
  assert.ok(track.next([torso(105)],.425).stop);
  assert.ok(create([torso()],0,0).next([torso(),torso(102,100,[0,0,220])],.125).stop);
});
test('strong clothing changes, orientation flips, rapid translation and out-of-order frames veto a match',()=>{
  for(const p of [torso(102,100,[225,25,62]),{...torso(),dy:-60},torso(170),null]){
    assert.ok(create([torso()],0,0).next([p],.125).stop);
  }
  assert.ok(create([torso()],0,1).next([torso()],1).stop);
});
test('a clear change of shorts vetoes the original track, never selects or trains a new one',()=>{
  const a={...torso(),legColor:[20,39,75]}, dim={...torso(),legColor:[1,16,46]};
  const other={...torso(),legColor:[230,150,24]};
  const run=create([a],0,0);
  assert.equal(run.next([dim],.125).index,0);
  assert.equal(run.next([torso()],.25).index,0);
  assert.equal(run.corroborated(other,other),false);
  assert.ok(run.next([other],.375).stop);
  assert.ok(run.next([a],.5).stop);
  assert.ok(create([a],0,0).next([a,other],.125).stop);
  // The opening frame has no leg evidence. Later views cannot supply a new baseline.
  const noLegs=create([torso()],0,0);
  assert.equal(noLegs.next([a],.125).index,0);
  assert.equal(noLegs.next([other],.25).index,0);
  const reset=create([other],0,0);
  assert.equal(reset.next([other],.125).index,0);
  const lanes=create([a,torso(300)],0,0);
  assert.equal(lanes.next([{...other,x:300,box:torso(300).box},a],.125).index,1);
});
test('a dark shadow, clipped colour or same hue at a different brightness cannot veto a track',()=>{
  const red={...torso(),legColor:[185,53,43]};
  for(const legColor of [[92,26,21],[235,103,93],[8,2,2],[247,247,246]]){
    const run=create([red],0,0);
    assert.equal(run.next([{...torso(),legColor}],.125).index,0);
  }
});
test('a profile colour mismatch must come from the same near leg and neither shirt',()=>{
  const outfit=(color,side=0)=>({...torso(100,100,[63,64,67]),profileLeg:{color,side}});
  const seed=outfit([62,60,62]);
  const run=create([seed],0,0);
  assert.equal(run.next([outfit([181,25,19],1)],.125).index,0);
  assert.equal(run.next([outfit([70,65,63])],.25).index,0);
  assert.ok(run.next([outfit([181,25,19])],.375).stop);
});
test('single visible side yields the same aspect-correct torso in two orientations',()=>{
  for(const [w,h] of [[720,406],[406,720]]){
    const pts=Array(33).fill(null);
    pts[11]={x:100/w,y:100/h,visibility:.9};pts[23]={x:100/w,y:160/h,visibility:.8};
    assert.equal(Math.round(body(pts,torso(),w,h).span),60);
    pts[11].visibility=.1;
    assert.equal(body(pts,torso(),w,h),null);
  }
});

test('a second image scale must agree on clothing, shoulders, hips and legs of both estimates',()=>{
  const points=Array.from({length:33},(_,i)=>({x:.4+i/500,y:.5,visibility:.9}));
  const ok=(other,look=torso())=>ReviewTracking.agrees([points,other],points,720,406,torso(),look);
  assert.equal(ok(points),true);
  assert.equal(ok(points,torso(100,100,[255,0,0])),false);
  assert.equal(ok(points,{...torso(),shirt:null}),false);
  const changed=points.slice();changed[24]={x:.8,y:.5,visibility:.9};
  assert.equal(ok(changed),false);
  const absent=points.slice();absent[26]=absent[27]=null;
  assert.equal(ok(absent),false);
});

test('a stable distant neighbour can justify another look, never a change of target',()=>{
  const p=torso(), q=torso(310), twin=torso(102);
  function started(){
    const t=create([p,q],0,0);
    assert.equal(t.missed([q],.125),false);
    assert.equal(t.next([q,p],.125).index,1);
    return t;
  }
  const t=started();
  assert.ok(t.missed([q],.25));
  assert.ok(t.missed([twin,q,p],.29));
  assert.equal(t.next([q,p],.333).index,1);
  const lost=started();
  assert.ok(lost.missed([q],.25));
  assert.ok(lost.next([q],.333).stop);
  assert.ok(lost.next([q,p],.375).stop);
  for (const frame of [[null],[q,p],[q,torso(155),p],[torso(175)],[torso(300,100,[255,0,0])],
                       [q,torso(102,100,[255,0,0]),p],[p,q,torso(300)],[q,twin,p,twin]]){
    assert.equal(started().missed(frame,.25),false);
  }
  assert.equal(started().missed([q],.34),false);
  const closeLane=create([p,torso(200)],0,0);
  closeLane.next([p,torso(200)],.125);
  assert.equal(closeLane.missed([torso(200)],.25),false);
});

test('resampling an isolated miss never advances the chosen body or bridges a crossing',()=>{
  const p=torso(), q=torso(260);
  const track=create([p],0,0);
  assert.equal(track.missed([],0.125),true);
  assert.equal(track.missed([q],.166),true);
  assert.equal(track.missed([null],.166),false);
  assert.equal(track.missed([p,q],.166),false);
  assert.equal(track.missed([p],.166),false);
  assert.equal(track.next([p],.208).index,0);
  assert.equal(track.missed([], .46),false);
  assert.ok(track.next([q],.46).stop);
  assert.equal(track.missed([], .48),false);
  const multi=create([p,q],0,0);
  assert.equal(multi.missed([q],.125),false);
  assert.ok(multi.next([q],.125).stop);
});

test('a missed lane must stay empty with its established neighbour well away',()=>{
  const selected=torso(300), other=torso(90);
  const t=create([selected,other],0,0);
  assert.equal(t.lane([other],.125,400),null);
  assert.equal(t.next([other,selected],.125).index,1);
  const r=t.lane([other],.25,400);
  assert.ok(r.left>other.x && r.left<selected.x && r.left+r.width<=400);
  for(const sample of [[],[other,null],[other,selected],[other,torso(278)],
                       [torso(148)],[torso(100,185)],[{...other,box:{...other.box,width:.65}}]]){
    assert.equal(t.lane(sample,.25,400),null);
  }
  assert.equal(t.lane([other],.125,400),null);
  assert.equal(t.lane([other],.34,400),null);
  assert.equal(t.next([other,selected],.25).index,1);
  assert.ok(t.next([other],.375).stop);
  assert.equal(t.lane([other],.4,400),null);
  assert.equal(t.corroborated(selected,selected),false);
});

test('unrelated clothes, uncertain appearance, motion and conflicting body estimates veto lane recovery',()=>{
  const t=create([torso()],0,0);
  assert.ok(t.corroborated(torso(102),torso(103)));
  for(const b of [null,torso(115),torso(101,100,null),torso(101,100,[230,40,30]),
                  {...torso(),dy:-60}, {...torso(),span:31}]){
    assert.equal(t.corroborated(torso(),b),false);
    assert.equal(t.corroborated(b,torso()),false);
  }
});

test('lane recovery needs shoulder, hip, knee and ankle on the same visible side in both views',()=>{
  const side=()=>Array.from({length:33},(_,i)=>({x:.4,y:.5,visibility:(i%2===1)?1:0}));
  const first=side(),second=side();
  const agree=()=>ReviewTracking.sameSide(first,second,400,300,60);
  assert.ok(agree());
  second[25].visibility=0;
  second[26].visibility=1;
  assert.equal(agree(),false);
  second[25].visibility=1;
  second[27].x=.5;
  assert.equal(agree(),false);
  second[27].x=.4;
  first[11].presence=.1;
  assert.equal(agree(),false);
});

test('one alternating miss retains two recent sightings, never a stale companion or an empty scene',()=>{
  const p=torso(300),q=torso(90);
  const t=create([p,q],0,0);
  t.next([p,q],.125);
  t.next([p],.25);
  assert.ok(t.lane([q],.375,400));
  assert.equal(t.lane([q],.41,400),null);
  assert.equal(t.lane([],.375,400),null);
  assert.equal(t.lane([null],.375,400),null);
  assert.equal(t.lane([torso(90,100,[20,20,240])],.375,400),null);
  assert.equal(t.lane([torso(90),torso(94)],.375,400),null);
  t.next([p],.375);
  assert.equal(t.lane([q],.5,400),null);
});

// Replay the worker with controlled detections so each independent veto can
// be tested, including handedness and frames that must not advance a count.
function mirroredReplay(options={}) {
  const vm=require('node:vm');
  const scene=[], samples=[], transforms=[];
  function pose(x=0) {
    const p=Array.from({length:33},()=>({x:.4+x,y:.55,visibility:1}));
    for(const side of [0,1])for(const [joint,dx,y] of [[11,0,.25],[23,0,.5],[25,-.12,.56],[27,-.1,.8]]){
      p[joint+side]={x:.4+x+dx+.035*side,y,visibility:1};
    }
    return p;
  }
  function flip(p){
    return p.map((_,i)=>{
      if(i<11)return null;
      const q=p[i%2?i+1:i-1];
      return q?{...q,x:1-q.x}:{x:0,y:0,visibility:0};
    });
  }
  class Canvas {
    constructor(w,h){this.width=w;this.height=h;}
    getContext(){return {drawImage(){},getImageData(){return options.pixels;},setTransform(...args){transforms.push(args);}};}
    transferToImageBitmap(){return {close(){}};}
  }
  const sandbox={importScripts(){},OffscreenCanvas:Canvas,ReviewTracking,
    self:{},detector:{detect(){assert.ok(scene.length,'unexpected extra inference');return {landmarks:scene.shift()};}},
    OutfitMatcher:{people(_,list){return list.map(p=>p[11].detected || torso(Math.round(p[11].x*400),100,p[11].shirt));}},
    RepCycles:{create(){return {hold(){return true;},add(t,p){samples.push([t,p]);}};}}};
  const worker=require('node:fs').readFileSync(require.resolve('../dist/review-worker.js'),'utf8');
  vm.runInNewContext(worker,sandbox);
  const image=options.waist || options.pixels?{width:720,height:406}:{width:400,height:300};
  async function run(time,poses,retryLast=false){
    scene.push(poses);
    return sandbox.run({type:'sample',image,time,retryLast});
  }
  async function trial(){
    if(options.thigh){
      const [a,x,previous]=thighViews().map(({body,pose})=>{pose[11].detected=body;return pose;});
      const sample=(time,stamp)=>sandbox.run({type:'sample',image,time,stamp});
      const frame=t=>({pts:t,duration:.125});
      scene.push([a]);
      await sandbox.run({type:'preview',image,time:0});
      await sandbox.run({type:'select',index:0,kind:options.kind||'squat'});
      for(const t of [.125,.25,.375]){
        const prior=structuredClone(previous);
        if(t===.125 && options.heel){
          prior[28].visibility=.3;
          if(options.noToe)prior[32]=null;
        }
        if(t===.25 && options.step)prior[27].x-=.04;
        const far=pose(-.25);far[11].detected=torso(65);
        scene.push(options.crowd && t===.125?[prior,far]:[prior]);
        assert.ok((await sample(t,frame(t))).ok);
      }
      if(options.moved)options.pixels.data.fill(255);
      if(options.upright)[x[23].y,x[11].y]=[x[11].y,x[23].y];
      if(options.standing)x[28].y=.94;
      if(options.different)x[11].detected.shirt=[0,0,255];
      // The detector always emits all 33 landmarks, including hidden joints.
      for(let k=11;k<=32;k++)a[k]??={x:0,y:0,visibility:0};
      const first=structuredClone(a);
      if(options.clash)first[25].x+=.09;
      const left=flip(a);
      scene.push(options.reverse?[x,a]:[a,x],options.scaledPair?[a,x]:[first],
        options.mirrorPair?[left,left]:[left],options.missing?[]:[flip(a)]);
      return sample(.5,options.unstamped?null:options.gap?{pts:.5,duration:.35}:frame(.5));
    }
    if(options.pixels){
      const [a,x,b,y,u,v,r,s,t]=stationaryViews().map(({body,pose})=>{
        body.shirt??=[120,121,82];
        pose[11].detected=body;
        return pose;
      });
      const sample=(time,pts,duration,retryLast=false)=>sandbox.run({type:'sample',image,time,stamp:{pts,duration},retryLast});
      scene.push([r],[r],[r]);
      await sandbox.run({type:'preview',time:2.995,image});
      await sandbox.run({type:'select',index:0,kind:'squat'});
      assert.ok((await sample(3.12,3.11,.121)).ok);
      assert.ok((await sample(3.245,3.231,.176)).ok);
      assert.ok((await sample(3.37,3.231,.176)).held);
      // Model the preceding verified duplicate. The second ambiguity
      // uses all six observations from the Android fixture verbatim.
      const extra=structuredClone(s);
      extra[26].visibility=.20;
      scene.push([s,extra],[s,extra],[flip(s)],[flip(s)]);
      assert.ok((await sample(3.495,3.407,.285)).verifiedResume);
      assert.ok((await sample(3.62,3.407,.285)).held);
      scene.push([t]);
      assert.ok((await sample(3.745,3.692,.180)).ok);
      if(options.change)options.change(options.pixels);
      scene.push([a,x],[a,x],[a,x],[b,y],[flip(u)],[flip(v)]);
      for(const dt of [0,1/24])assert.ok((await sample(3.87+dt,3.872,.207)).retry);
      return sample(3.87+2/24,3.872,.207,true);
    }
    if(options.waist){
      const [a,x,b,y,u,v,...history]=(options.frame||waistViews()).map(({body,pose})=>{
        pose[11].detected=body;
        return pose;
      });
      const bystander=pose(-.25);
      bystander[11].detected=torso(90);
      scene.push(options.crowd?[a,bystander]:[a]);
      await sandbox.run({type:'preview',time:0,image});
      await sandbox.run({type:'select',index:0,kind:options.pushup?'pushup':'squat'});
      for(let k=1;k<=5;k++){
        const prior=structuredClone(history[Math.max(0,k-3)]);
        if(options.move && k===3)prior[27].x+=.09;
        assert.ok((await run(k/8,[prior])).ok);
      }
      if(options.clash)v[23].x+=.12;
      for(const dt of [0,1/24])assert.ok((await run(.75+dt,[x,a])).retry);
      scene.push([x,a],[b,y],[flip(u)],[flip(v)]);
      return sandbox.run({type:'sample',time:.75+2/24,image,retryLast:true});
    }
    scene.push([pose()]);
    await sandbox.run({type:'preview',image,time:0});
    await sandbox.run({type:'select',index:0,kind:options.kind||'squat'});
    await run(.125,options.neighbour?[pose(),pose(.45)]:[pose()]);
    await run(.25,[pose()]);
    const stamp={pts:.375,duration:.25};
    if(options.hold){
      scene.push([pose()]);
      assert.ok((await sandbox.run({type:'sample',image,time:.375,stamp})).ok);
      const held=await sandbox.run({type:'sample',image,time:.5,stamp});
      if(!held.held)return held;
    }else await run(.375,[pose()]);
    const pair=()=>{
      const second=pose(.002);
      if(!options.clear)second[26].visibility=.2;
      if(options.otherShirt)second[11].shirt=[0,0,230];
      if(options.secondFoot)second[27].x+=.10;
      if(options.straight)second[25].y=.72;
      if(options.hidden)second[25].visibility=.2;
      return [pose(),second];
    };
    if(!options.hold)for (const t of [.5,.5+1/24]){
      const check=await run(t,pair());
      if(!check.retry)return check;
    }
    const a=pose(), b=pose();
    if(options.otherKnee)b[25].x-=.12;
    if(options.swapSide)b[27].visibility=.25;
    if(options.otherLook)a[11].shirt=[0,0,240];
    const scaled=pair();
    if(options.third)scaled.push(pose(.45));
    if(options.merged)scene.push(pair(),[pose()],scaled,[flip(a)],[flip(b)]);
    else scene.push(pair(),options.justOne?[a]:scaled,options.double?[flip(a),flip(b)]:[flip(a)],options.noBody?[]:[flip(b)]);
    if(options.resume){
      const sample=(time,pts,duration,retryLast=false)=>sandbox.run({type:'sample',image,time,stamp:{pts,duration},retryLast});
      assert.equal((await sample(.625,.625,.25)).verifiedResume,true);
      assert.ok((await sample(.75,.625,.25)).held);
      if(options.resume!=='noSolo'){
        const solo=pose();
        scene.push([solo]);
        assert.ok((await sample(.875,.875,.125)).ok);
      }
      const time=options.resume==='noSolo'?.875:1;
      const at=options.resume==='overlap'?time-.025:time;
      const ambiguous=pair();
      if(options.resume==='move')for(const p of ambiguous)for(const i of [27,28])p[i].x+=.15;
      scene.push(ambiguous,pair(),[flip(pose())],options.resume==='extra'?[flip(pose()),flip(pose(.3))]:[flip(pose())]);
      return sample(time,at,.2,true);
    }
    if(options.hold)return sandbox.run({type:'sample',image,time:.625,stamp:options.unstamped?null:{pts:.625,duration:.125}});
    return sandbox.run({type:'sample',image,time:.5+2/24,retryLast:true});
  }
  return {trial,samples,transforms};
}
test('a persistent duplicate at squat depth needs two unique mirror views and counts only one sample',async()=>{
  const replay=mirroredReplay();
  assert.ok((await replay.trial()).ok);
  assert.deepEqual(replay.transforms,[[-1,0,0,1,348,0],[-1,0,0,1,288,0]]);
  assert.deepEqual(replay.samples.map(s=>s[0]),[0,.125,.25,.375,.5+2/24]);
  const restored=replay.samples.at(-1)[1];
  assert.equal(restored[0],null);
  assert.ok(Math.abs(restored[27].x-.3)<1e-6);
  assert.ok(Math.abs(restored[28].x-.335)<1e-6);
});
test('conflicting joints, two visible people, bystanders and pushups cannot use squat recovery',async()=>{
  for (const option of ['clear','secondFoot','straight','hidden','third','double','noBody',
                         'otherKnee','otherLook','otherShirt','swapSide','neighbour','kind']){
    const replay=mirroredReplay({[option]:option==='kind'?'pushup':true});
    const result=await replay.trial();
    assert.ok(!result.ok && (result.stop||result.retry),option);
    assert.equal(replay.samples.length,4,option);
    if(['clear','otherShirt','third','neighbour','kind'].includes(option))
      assert.equal(replay.transforms.length,0,option);
  }
});

// Rounded coordinates from the 720 x 406 public squat-recorded.webm
// regression. Two normal views and two horizontal reflections, in source
// coordinates. These are test data, never part of the shipped application.
function waistViews(){
  // Android VP8 replay. The two original and two scaled detections,
  // both mirrors and three preceding solo frames, in display pixels.
  const frame=[
    [[117,116,82],[[399.776,212.318,100],[440.052,203.392,99.99],[427.688,294.883,100],[447.184,293.804,99.99],[375.806,315.051,99.22],[428.543,323.702,27.22],[402.416,374.385,98.65],[451.764,360.44,51.72]]],
    [[87,69,52],[[406.195,254.003,100],[419.808,253.258,100],[389.725,304.646,100],[398.087,301.31,100],[368.872,324.335,97.2],[394.241,316.895,63.39],[391.638,355.121,97.98],[440.447,356.546,85.42]]],
    [[117,114,78],[[399.565,218.311,100],[448.114,208.431,99.99],[424.859,298.378,100],[450.299,295.88,100],[381.764,316.895,97.83],[443.135,318.531,34.58],[403.108,375.14,97.39],[452.648,358.161,60.08]]],
    [[77,66,47],[[412.873,248.747,100],[428.388,253.302,100],[394.602,302.453,100],[403.236,301.971,100],[368.426,325.947,97.76],[395.786,319.912,68.37],[391.877,360.239,97.46],[443.365,355.097,82.35]]],
    [[105,105,75],[[397.113,219.518,100],[438.085,211.812,99.99],[427.579,299.043,100],[450.523,297.663,99.99],[373.643,314.233,99.71],[427.357,322.997,87.32],[404.516,379.412,98.25],[453.277,363.078,95.27]]],
    [[109,108,77],[[397.042,216.541,100],[438.316,210.361,99.99],[427.117,296.032,100],[450.763,295.853,99.99],[380.66,326.005,99.78],[426.867,321.396,88.39],[403.4,376.46,98.52],[453.19,362.59,95.26]]],
    [[107,104,72],[[393.397,203.171,99.99],[442.623,196.1,99.95],[429.55,288.213,99.98],[458.924,286.637,99.96],[366.986,306.44,97.66],[433.399,311.59,26.72],[402.84,375.083,97.16],[452.081,360.313,40.17]]],
    [[109,108,75],[[394.254,207.96,100],[440.799,201.856,99.97],[428.119,288.6,99.99],[453.958,287.87,99.98],[370.61,309.519,99.15],[434.29,314.4,23.17],[404.098,378.775,98.75],[454.723,361.319,42.06]]],
    [[113,113,79],[[395.176,213.718,100],[442,202.889,99.99],[420.474,290.592,100],[442.197,288.682,99.99],[371.305,313.707,98.79],[427.987,317.386,27.81],[402.217,376.657,98.17],[450.411,356.094,50.41]]]
  ];
  return observations(frame);
}
function observations(frame){
  return frame.map(([shirt,joints])=>{
    const pose=Array(33).fill(null);
    [11,12,23,24,25,26,27,28].forEach((i,j)=>{
      const [x,y,v]=joints[j];
      pose[i]={x:x/720,y:y/406,visibility:v/100};
    });
    const torso=joints.slice(0,4), xs=torso.map(j=>j[0]/720),ys=torso.map(j=>j[1]/406);
    const width=Math.max(...xs)-Math.min(...xs),height=Math.max(...ys)-Math.min(...ys);
    const pad=Math.max(.015,Math.max(width,height)*.15);
    const box={x:Math.min(...xs)-pad,y:Math.min(...ys)-pad,width:width+pad*2,height:height+pad*2};
    return {pose,body:body(pose,{shirt,box},720,406)};
  });
}
test('a nested waist box requires two matching detections of planted feet and independent reflection agreement',()=>{
  const [a,x,b,y,u,v,...history]=waistViews();
  const prior=history.map(v=>v.pose);
  assert.equal(ReviewTracking.sameSquat([a,x,b,y],720,406),false);
  for(const views of [[a,x,b,y],[x,a,b,y],[a,x,y,b],[x,a,y,b]]){
    const strong=ReviewTracking.nestedSquat(views,prior,720,406);
    assert.deepEqual(strong,[a,b]);
    assert.ok(ReviewTracking.sameSquat([...strong,u,v],720,406));
  }
  v.pose[28].x+=.15;
  assert.equal(ReviewTracking.sameSquat([a,b,u,v],720,406),false);
});
test('unseen feet, shifted stance, extra people and conflicting clothing veto nested recovery',()=>{
  const reject=(views,prior)=>assert.equal(ReviewTracking.nestedSquat(views,prior,720,406),null);
  const base=waistViews().slice(0,4), stance=base[0].pose;
  reject(base,[]);
  reject(base,[stance,stance]);
  reject([...base,base[0]],[stance,stance,stance]);
  for(const change of [
    v=>v[1].pose[27].x-=.065,
    v=>v[1].pose[25].visibility=.5,
    v=>v[3].pose[25].x-=.02,
    v=>{v[1].pose[25].x-=.01;v[3].pose[25].x-=.001;},
    v=>{v[2].pose[26].visibility=1;v[3].pose[26]=v[2].pose[26];v[3].pose[25].visibility=.1;},
    v=>v[3].pose[28].visibility=.2,
    v=>v[1].body.shirt=[240,20,20],
    v=>v[3].body.box.x-=.09,
    v=>v[3].pose[11].y-=.1,
    v=>v[0].body.shirt=null,
    v=>v[1].body.span=87,
    v=>v[1].body=null
  ]){
    const views=waistViews().slice(0,4);
    change(views);
    reject(views,[stance,stance,stance]);
  }
  const old=waistViews()[0].pose;
  old[27].x-=.1;
  reject(base,[old,stance,stance]);
  old[28]=null;
  old[27]=stance[27];
  reject(base,[old,old,old]);
});

test('the observed nested torso can only be resolved after an uninterrupted solo selection',async()=>{
  const replay=mirroredReplay({waist:true});
  assert.equal((await replay.trial()).ok,true);
  assert.equal(replay.samples.length,7);
  assert.equal(replay.samples.at(-1)[0],.75+2/24);
  assert.equal(replay.transforms.length,2);
  for(const veto of ['crowd','move','clash','pushup']){
    const other=mirroredReplay({waist:true,[veto]:true});
    assert.ok(!(await other.trial()).ok,veto);
    assert.equal(other.samples.length,6,veto);
  }
});

// Android 15 VP8 camera observations from the session and opening regression clips.
// In each group the 6 current observations are followed by the last 3 solo frames.
const interruptedSquats={
  session:[
    [[124,126,82],[[408.195,218.766,100],[452.146,211.685,99.99],[426.667,297.471,100],[448.152,297.62,100],[383.604,312.426,98.51],[433.707,315.376,34.18],[401.816,373.45,97.63],[452.875,358.497,59.97]]],
    [[89,79,61],[[406.608,250.444,100],[422.341,252.376,100],[390.641,302.381,100],[400.135,300.781,99.99],[370.971,325.618,98.39],[398.821,317.489,51.5],[392.606,360.897,98.86],[446.48,355.89,72.48]]],
    [[116,116,78],[[409.179,227.43,99.99],[453.036,224.165,99.97],[429.554,302.307,100],[453.046,303.057,99.99],[385.235,318.269,98.43],[442.339,320.38,37.47],[400.833,373.315,97.23],[452.859,359.96,58.4]]],
    [[82,67,48],[[412.086,249.123,100],[426.121,245.09,100],[395.933,303.953,100],[403.58,298.688,100],[367.316,324.422,97.47],[389.391,314.576,39.6],[392.602,363.953,97.27],[438.925,353.544,52.99]]],
    [[109,108,76],[[396.725,221.768,100],[440.956,214.237,99.99],[427.317,299.725,100],[451.686,298.44,99.98],[380.008,329.32,98.18],[432.029,326.327,72.55],[403.143,376.387,94.45],[453.179,362.86,92.21]]],
    [[108,109,76],[[396.649,218.969,100],[442.297,212.36,99.99],[427.354,298.898,100],[452.708,297.245,99.98],[381.627,328.989,98.35],[432.25,323.814,70.18],[403.507,376.539,94.38],[453.28,362.161,88.97]]],
    [[105,103,69],[[392.29,204.359,99.99],[442.98,196.681,99.96],[427.398,286.993,99.99],[457.281,286.292,99.97],[366.636,305.374,98.59],[436.189,312.017,28.55],[403.255,377.903,98.49],[453.227,360.55,44.98]]],
    [[113,113,75],[[393.063,206.323,100],[441.688,198.845,99.98],[428.304,286.619,100],[455.7,286.669,99.99],[371.545,308.96,99.22],[432.191,314.192,24.73],[404.036,377.962,98.76],[455.42,361.293,44.38]]],
    [[112,111,77],[[397.388,214.075,100],[442.117,203.512,99.99],[420.157,290.122,100],[442.057,288.036,100],[368.69,311.1,99.11],[427.103,314.427,29.38],[401.583,376.318,98.82],[450.575,355.833,53.84]]]
  ],
  opening:[
    [[123,124,84],[[400.45,215.201,100],[442.815,204.821,99.99],[429.289,296.814,99.99],[450.696,294.986,99.98],[375.334,315.06,99.32],[434.271,322.44,27.71],[404.146,378.082,98.6],[453.16,360.626,49.57]]],
    [[88,70,52],[[406.857,253.455,100],[419.49,252.466,100],[391.407,304.102,100],[399.187,300.725,100],[372.474,325.792,98.04],[397.673,318.418,62.3],[396.963,356.231,98.63],[443.233,355.808,85.6]]],
    [[119,121,84],[[399.814,215.961,100],[443.791,205.743,99.99],[427.971,298.276,100],[451.394,295.708,99.99],[372.91,311.126,98.9],[437.362,316.074,23.38],[401.819,375.922,97.3],[448.785,356.81,35.05]]],
    [[84,69,48],[[407.414,254.544,100],[416.633,254.284,100],[392.059,304.86,99.99],[398.144,301.827,99.99],[375.775,325.432,96.69],[397.608,317.172,39.88],[400.301,360.956,97.64],[444.35,352.891,63.37]]],
    [[110,109,78],[[395.858,221.829,100],[442.516,213.008,99.99],[427.686,301.613,100],[453.539,297.94,99.99],[380.514,328.277,98.96],[433.405,326.031,81.08],[402.902,376.409,95.95],[454.085,362.824,92.67]]],
    [[115,114,80],[[397.979,220.839,100],[440.751,211.089,99.99],[430.143,300.488,100],[454.628,296.736,99.99],[373.141,314.279,99.48],[432.4,322.33,85.2],[403.255,376.275,97.69],[453.37,363.365,94.86]]],
    [[100,98,65],[[392.875,205.693,99.98],[437.7,196.139,99.91],[430.509,290.786,99.98],[458.644,288.125,99.95],[366.662,306.353,97.1],[429.812,312.975,25.42],[403.82,378.184,96.89],[452.769,360.123,40.89]]],
    [[105,107,72],[[392.044,207.193,99.99],[439.212,199.751,99.94],[428.569,292.943,99.99],[453.91,288.874,99.97],[370.253,307.742,97.71],[428.683,313.412,32.21],[404.237,377.359,97.3],[455.484,361.709,53.83]]],
    [[127,127,88],[[405.233,214.296,99.99],[449.755,207.843,99.98],[426.107,291.187,99.99],[449.952,291.821,99.97],[384.761,317.917,99.15],[437.003,318.966,21.24],[402.725,379.326,98.52],[453.001,358.868,34.55]]]
  ]
};

for(const [clip,rows] of Object.entries(interruptedSquats)){
  test(clip+' needs two matching mirror poses and cannot introduce a second sample',async()=>{
    const [a,x,b,y,u,v,...history]=observations(rows);
    const prior=history.map(h=>h.pose);
    for(const views of [[a,x,b,y],[x,a,y,b]]){
      assert.equal(ReviewTracking.nestedSquat(views,prior,720,406),null);
      assert.equal(ReviewTracking.nestedSquat(views,prior,720,406,[u]),null);
      assert.deepEqual(ReviewTracking.nestedSquat(views,prior,720,406,[u,v]),[a,b]);
      assert.deepEqual(ReviewTracking.nestedSquat(views,prior,720,406,[v,u]),[a,b]);
    }
    const play=mirroredReplay({waist:true,frame:observations(rows)});
    assert.ok((await play.trial()).ok);
    assert.equal(play.samples.length,7);
    assert.equal(play.transforms.length,2);
    for(const option of ['crowd','move','clash','pushup']){
      const other=mirroredReplay({waist:true,frame:observations(rows),[option]:true});
      assert.ok(!(await other.trial()).ok,option);
      assert.equal(other.samples.length,6);
    }
  });
  test(clip+' rejects shifted feet, crossed knees, missing evidence and a different shirt',()=>{
    for(const edit of [
      v=>v[5].pose[28].visibility=.52,
      v=>v[4].pose[27].x+=.07,
      v=>v[1].pose[25].x+=.07,
      v=>v[3].pose[27].y+=.10,
      v=>v[3].body.shirt=[18,230,40],
      v=>v[4].body.shirt=[220,0,0],
      v=>{v[6].pose[28]=v[7].pose[28]=null;},
      v=>{v[0].pose[28].visibility=v[2].pose[28].visibility=.25;},
      v=>{v[0].pose[26].visibility=v[2].pose[26].visibility=1;v[2].pose[28].visibility=1;}
    ]){
      const frames=observations(rows);
      edit(frames);
      assert.equal(ReviewTracking.nestedSquat(frames.slice(0,4),frames.slice(6).map(x=>x.pose),
        720,406,frames.slice(4,6)),null,edit.toString());
    }
  });
}

test('a held video sample never clears a neighbour or substitutes a new person',()=>{
  const a=torso(),b=torso(290);
  const two=create([a,b],0,0);
  assert.equal(two.hold(.125),false);
  assert.equal(two.next([a],.125).index,0);
  assert.equal(two.hold(.25),false);
  for(const other of [torso(100,100,[220,20,42]),torso(230),{...a,dy:-60}]){
    const solo=create([a],0,0);
    assert.equal(solo.hold(.125),true);
    assert.ok(solo.next([other],.25).stop);
    assert.equal(solo.hold(.375),false);
  }
  const solo=create([a],0,1);
  assert.equal(solo.hold(1),false);
  assert.equal(solo.hold(1.25),false);
  assert.ok(solo.next([a],1.375).stop);
  assert.equal(create([torso(100,100,null)],0,0).hold(.125),false);
});

test('a duplicate after a hold needs a planted foot and independent corroboration at the same timestamp',async()=>{
  const replay=mirroredReplay({hold:true});
  assert.equal((await replay.trial()).verifiedResume,true);
  assert.deepEqual(replay.samples.map(s=>s[0]),[0,.125,.25,.375,.625]);
  for(const option of ['clear','otherShirt','secondFoot','neighbour','third','double','noBody','justOne',
      'unstamped','otherLook','otherKnee','hidden','swapSide','kind']){
    const check=mirroredReplay({hold:true,[option]:option==='kind'?'pushup':true});
    const result=await check.trial();
    assert.ok(result.stop,option);
    assert.equal(check.samples.length,4,option);
  }
});

test('one merged detection on a held frame still requires a pair at the other scale and both mirrors',async()=>{
  const replay=mirroredReplay({hold:true,merged:true});
  assert.equal((await replay.trial()).verifiedResume,true);
  assert.equal(replay.transforms.length,2);
  assert.equal(replay.samples.length,5);
  for(const option of ['third','otherKnee','otherShirt','otherLook','clear','secondFoot']){
    const check=mirroredReplay({hold:true,merged:true,[option]:true});
    assert.ok((await check.trial()).stop,option);
    assert.equal(check.samples.length,4);
  }
});

test('a second ambiguity following a hold needs an intervening unique frame, planted stance and both mirrors',async()=>{
  const check=mirroredReplay({hold:true,resume:'solo'});
  assert.equal((await check.trial()).ok,true);
  assert.deepEqual(check.samples.map(s=>s[0]),[0,.125,.25,.375,.625,.875,1]);
  assert.equal(check.transforms.length,4);
  for(const resume of ['noSolo','move','overlap','extra']){
    const other=mirroredReplay({hold:true,resume});
    const result=await other.trial();
    assert.ok(!result.ok && (resume==='noSolo'?result.stop:result.retry),resume);
    assert.equal(other.samples.length,resume==='noSolo'?5:6);
  }
});

// 3.872 s of public squat-held.webm. These six views and three prior
// poses came from the Android test only. No images or user data here.
function stationaryViews(){
  return observations([
    [[122,123,83],[[401.679,215.941,100],[444.698,204.584,100],[428.677,297.753,100],[450.322,294.447,100],[372.282,314.702,99.03],[434.585,320.613,27.54],[404.016,374.112,97.3],[450.832,357.259,41.1]]],
    [[92,81,57],[[403.51,255.497,100],[415.294,255.574,100],[386.872,303.184,100],[392.177,301.188,99.99],[380.598,335.067,98.93],[386.005,324.596,18.34],[407.238,360.003,98.93],[414.379,346.419,32.39]]],
    [[115,117,81],[[402.348,220.898,100],[445.713,215.457,99.99],[429.845,300.978,100],[452.592,297.9,100],[373.267,311.852,98.15],[436.057,314.826,19.97],[403.181,376.154,95.3],[447.138,355.25,29.91]]],
    [[81,66,46],[[410.436,247.313,100],[427.859,257.775,100],[390.332,302.575,100],[399.436,304.48,99.99],[370.143,324.51,98.91],[398.217,324.069,82.38],[391.762,361.562,99.29],[441.42,357.291,90.06]]],
    [[112,111,77],[[394.856,219.265,100],[440.988,206.95,99.99],[426.987,299.815,100],[453.034,293.98,99.99],[376.684,315.088,99.16],[433.359,319.869,83.22],[402.737,374.82,97.17],[452.596,361.372,94.45]]],
    [[105,105,73],[[394.068,222.6,100],[441.72,217.214,99.99],[426.804,300.41,100],[454.429,300.207,99.98],[382.441,329.468,99.1],[432.833,324.317,80.32],[402.983,377.256,95.19],[453.726,363.167,90.25]]],
    [null,[[404.671,169.309,99.99],[452.046,171.429,99.92],[433.765,269.51,99.99],[458.486,265.073,99.97],[370.523,298.124,98.93],[434.579,302.83,44.44],[409.051,380.916,99.07],[455.015,361.095,66.09]]],
    [null,[[397.644,194.092,100],[443.92,186.088,99.99],[430.213,282.292,100],[461.751,278.685,99.99],[377.514,312.993,99.41],[437.711,315.74,74.94],[406.072,380.318,98.53],[455.184,363.772,91.69]]],
    [null,[[402.894,211.952,100],[445.165,204.067,99.99],[424.462,289.838,100],[446.901,290.152,99.99],[368.968,313.246,99.69],[433.273,317.358,42.24],[401.546,379.106,99.44],[453.628,357.91,67.26]]]
  ]);
}

test('a missing far ankle requires an unchanged, textured patch and a single consistent stance',()=>{
  function verify(edit=()=>{}){
    const views=stationaryViews(),history=views.slice(6).map(v=>v.pose);
    const prior=views[8];
    // Synthetic colour pattern. The observation table only stores joints
    // for the three previous frames, so supply a matching anchor here.
    prior.body.shirt=[120,121,82];
    const data=Buffer.alloc(720*406*4,255),image={data,width:720,height:406};
    for(let i=0;i<data.length;i+=4)if(i/4%720<415)data.fill(30,i,i+3);
    prior.grid=ReviewTracking.stanceGrid(image,prior.body);
    edit(views,image);
    assert.equal(ReviewTracking.nestedSquat(views.slice(0,4),history,720,406,views.slice(4,6)),null);
    return ReviewTracking.stillSquat(views.slice(0,4),history,720,406,views.slice(4,6),prior,image);
  }
  assert.ok(verify());
  for(const edit of [
    v=>v[8].grid=null, v=>v[8].body.shirt=[245,0,0],
    v=>v[3].pose[28].visibility=.25, v=>v[1].pose[28].visibility=.9,
    v=>v[3].pose[27].x+=.11, v=>v[1].pose[25].x-=.12,
    v=>v[5].pose[28].visibility=.5, v=>v[4].pose[27].x+=.15,
    v=>v[6].pose[27].y+=.11, v=>v[2].body.shirt=[230,55,0],
    (_,img)=>img.data.fill(255),
    (_,img)=>{for(let y=240;y<265;y++)img.data.fill(223,(y*720+360)*4,(y*720+388)*4);},
    (_,img)=>{for(let y=240;y<295;y++)for(let x=360;x<405;x++)img.data.fill(63,(y*720+x)*4,(y*720+x)*4+3);}
  ])assert.equal(verify(edit),null,String(edit));
});

test('held camera timeline emits just one observation for three seeks of one image',async()=>{
  for(const crossing of [false,true]){
    const data=Buffer.alloc(720*406*4,255);
    for(let i=0;i<data.length;i+=4)if(i/4%720<415)data.fill(30,i,i+3);
    const play=mirroredReplay({pixels:{width:720,height:406,data},change:crossing?()=>{
      for(let y=250;y<289;y++)for(let x=350;x<377;x++)data.fill(145,(720*y+x)*4,(720*y+x)*4+3);
    }:null});
    const result=await play.trial();
    assert.equal(!!result.ok,!crossing);
    assert.deepEqual(play.samples.map(s=>s[0]),[2.995,3.12,3.245,3.495,3.745,...(crossing?[]:[3.87+2/24])]);
  }
});

test('only a visible bent left-facing leg requests whole-frame reflection',()=>{
  const p=Array(33).fill(null);
  const place=(i,x,y)=>p[i]={x:x/720,y:y/406,visibility:.9,presence:.87};
  place(23,425,289);place(25,370,310);place(27,405,378);
  assert.equal(ReviewTracking.facingLeft(p,720,406),true);
  p[25].visibility=.39;
  assert.equal(ReviewTracking.facingLeft(p,720,406),false);
  place(25,456,310);
  assert.equal(ReviewTracking.facingLeft(p,720,406),false);
  place(23,425,205);place(25,411,305);
  assert.equal(ReviewTracking.facingLeft(p,720,406),false);
});

test('reflection restores left and right coordinates without propagating facial landmarks',()=>{
  const pose=Array.from({length:33},(_,i)=>({x:i/64,y:(i+1)/64,visibility:.95,presence:.9}));
  const restored=ReviewTracking.unflip(pose);
  assert.deepEqual(restored.slice(0,11),Array(11).fill(null));
  for(let i=11;i<33;i++){
    const from=pose[i%2?i+1:i-1];
    assert.deepEqual(restored[i],{...from,x:1-from.x});
  }
  assert.deepEqual(ReviewTracking.unflip(restored).slice(11),pose.slice(11));
});

// Rounded landmarks at PTS 3.796 of squat-thigh.webm. Only the selected
// athlete's real thigh and the detector's inverted extra torso are used.
function thighViews(){
  const views=observations([
    [[113,110,73],[[400,214,99],[444,206,99],[424,297,99],[447,295,99],[372,312,97],[432,322,30],[401,371,96],[453,361,55]]],
    [[101,74,51],[[432,329,99],[433,302,99],[388,307,99],[389,291,99],[403,350,83],[402,288,88],[391,350,73],[377,266,82]]],
    [[115,110,75],[[411,221,99],[452,219,99],[431,296,99],[456,297,99],[387,320,99],[445,322,31],[403,379,98],[453,360,45]]]
  ]);
  for(const p of [views[0].pose,views[2].pose]){
    p[30]={x:460/720,y:365/406,visibility:.68};
    p[32]={x:449/720,y:373/406,visibility:.52};
  }
  return views;
}
function thighTrial(options={}){
  const data=Buffer.alloc(720*406*4,255);
  for(let i=0;i<data.length;i+=4)if(i/4%720<415)data.fill(30,i,i+3);
  return mirroredReplay({thigh:true,pixels:{width:720,height:406,data},...options});
}
test('a stationary thigh needs a solo view at reduced size and in both mirrors, and counts once',async()=>{
  for(const options of [{},{reverse:true},{heel:true}]){
    const replay=thighTrial(options);
    assert.equal((await replay.trial()).ok,true);
    assert.deepEqual(replay.samples.map(s=>s[0]),[0,.125,.25,.375,.5]);
    assert.equal(replay.transforms.length,2);
    assert.equal(replay.samples.at(-1)[1][11].x,400/720);
  }
});
test('a second person, conflicting evidence or incomplete history vetoes thigh recovery',async()=>{
  for(const options of [{crowd:true},{upright:true},{standing:true},{different:true},{moved:true},
    {mirrorPair:true},{scaledPair:true},{missing:true},{clash:true},{step:true},{heel:true,noToe:true},
    {unstamped:true},{gap:true},{kind:'pushup'},{kind:'pulldown'}]){
    const replay=thighTrial(options);
    const verdict=await replay.trial();
    assert.ok(verdict.stop,JSON.stringify(options));
    assert.equal(replay.samples.length,4,JSON.stringify(options));
  }
});

// Nonfacial joints from the Android replay at 4.693s, in display pixels.
// Shirt colours are synthetic. Last three rows are the preceding stance.
function turnViews(){
  return observations([
    [[110,100,85],[[403.27,220.9,100],[448.98,211.9,100],[430.47,299.98,100],[455.07,299.12,100],[375.07,317.91,99],[443.27,321.35,18],[402.12,376.03,97],[451.26,358.66,23]]],
    [[110,100,85],[[404.02,254.9,100],[418.18,249.87,100],[391.87,304.63,100],[399.84,299.24,100],[374.7,324.24,93],[400.2,317.34,35],[400.07,360.01,95],[439.13,354.43,57]]],
    [[110,100,85],[[407.68,231.8,100],[453.4,225.54,100],[431.62,306.39,100],[457.73,304.75,100],[374.8,315.72,97],[445.77,318.75,24],[401.61,376.8,94],[450.85,358.15,33]]],
    [[110,100,85],[[406.33,254.16,100],[415.58,248.87,100],[393.94,305.81,100],[398.38,299.94,100],[369.98,323.56,97],[392.08,315.54,48],[392.92,367.29,98],[437.01,355.05,55]]],
    [[110,100,85],[[404.19,220.46,100],[448.45,218.87,100],[429.44,299.6,100],[454.71,298.69,100],[373.72,311.33,98],[443.62,317,33],[401.86,374.34,95],[450.73,358.2,45]]],
    [[110,100,85],[[414.4,248.99,100],[430.09,250.6,100],[396.99,306,100],[404.79,303.07,100],[370.04,325.9,98],[385.59,316,35],[395.17,367.34,98],[429.39,352.71,48]]],
    [[110,100,85],[[396.05,221.71,100],[441.96,215.73,100],[426.23,299.44,100],[453.13,299.22,100],[381.51,329.07,99],[433.18,327.13,78],[402.45,376.59,95],[453.94,363.08,89]]],
    [[110,100,85],[[398.88,221.72,100],[442.67,216.57,100],[427.52,301.55,100],[453.49,299.66,100],[381.43,327,100],[432.77,325.5,86],[402.67,376.31,98],[454.25,363.26,93]]],
    [[110,100,85],[[396.89,199.95,100],[447.14,198.69,100],[430.74,287.68,100],[460.36,285.52,100],[369.1,306.59,99],[438.56,311.06,23],[404.6,377.73,99],[452.79,357.87,38]]],
    [[110,100,85],[[398.22,211.39,100],[442.22,206.21,100],[431.31,292.34,100],[458.23,291.53,100],[368.91,306.2,96],[434.02,313.64,34],[403.33,373.72,95],[453.16,360.11,55]]],
    [[110,100,85],[[398.6,216.27,100],[438.7,205.47,100],[424.8,294.38,100],[444.97,291.88,100],[386.83,318.95,100],[426.78,320.74,37],[402.7,380.31,99],[449.87,359.11,66]]]
  ]);
}
test('a hidden far ankle needs a third independent pair and both complete reflections',()=>{
  const [a,x,b,y,c,z,u,v,...past]=turnViews();
  const prior=past.map(r=>r.pose);
  assert.equal(ReviewTracking.nestedSquat([a,x,b,y],prior,720,406,[u,v]),null);
  for(const pair of [[c,z],[z,c]]){
    assert.deepEqual(ReviewTracking.repeatedWaist([x,a,b,y],prior,720,406,[u,v],()=>pair),[a,b,c]);
  }
  for(const pair of [null,[],[c],[c,z,x],[a,x],[b,y]]){
    assert.equal(ReviewTracking.repeatedWaist([a,x,b,y],prior,720,406,[u,v],()=>pair),null);
  }
});
test('a changed shirt, a shifted stance, conflicting legs and weak views stop the extra check',()=>{
  for(const edit of [
    r=>r[5].body.shirt=[0,0,255], r=>r[4].body.shirt=null,
    r=>r[4].pose[28].visibility=.2, r=>r[5].pose[28].x-=.05,
    r=>r[5].pose[25].x+=.08, r=>r[5].pose[11].x+=.1,
    r=>{r[3].pose[26].visibility=1;r[5].pose[26]={x:.2,y:.2,visibility:1};},
    r=>r[6].pose[28].visibility=.6, r=>r[7].pose[27].x+=.12,
    r=>r[9].pose[28].visibility=.2, r=>r[10].pose[27].x-=.08,
    r=>r[1].pose[27].y+=.09, r=>r[3].pose[28]=null
  ]){
    const rows=turnViews();
    edit(rows);
    const [a,x,b,y,c,z,u,v,...prior]=rows;
    assert.equal(ReviewTracking.repeatedWaist([a,x,b,y],prior.map(r=>r.pose),
      720,406,[u,v],()=>[c,z]),null,edit.toString());
  }
});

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
    getContext(){return {drawImage(){},getImageData(){},setTransform(...args){transforms.push(args);}};}
    transferToImageBitmap(){return {close(){}};}
  }
  const sandbox={importScripts(){},OffscreenCanvas:Canvas,ReviewTracking,
    self:{},detector:{detect(){assert.ok(scene.length,'unexpected extra inference');return {landmarks:scene.shift()};}},
    OutfitMatcher:{people(_,list){return list.map(p=>p[11].detected || torso(Math.round(p[11].x*400),100,p[11].shirt));}},
    RepCycles:{create(){return {add(t,p){samples.push([t,p]);}};}}};
  const worker=require('node:fs').readFileSync(require.resolve('../dist/review-worker.js'),'utf8');
  vm.runInNewContext(worker,sandbox);
  const image=options.waist?{width:720,height:406}:{width:400,height:300};
  async function run(time,poses,retryLast=false){
    scene.push(poses);
    return sandbox.run({type:'sample',image,time,retryLast});
  }
  async function trial(){
    if(options.waist){
      const [a,x,b,y,u,v,...history]=waistViews().map(({body,pose})=>{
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
    await run(.375,[pose()]);
    const pair=()=>{
      const second=pose(.002);
      if(!options.clear)second[26].visibility=.2;
      if(options.otherShirt)second[11].shirt=[0,0,230];
      if(options.secondFoot)second[27].x+=.10;
      if(options.straight)second[25].y=.72;
      if(options.hidden)second[25].visibility=.2;
      return [pose(),second];
    };
    for (const t of [.5,.5+1/24]){
      const check=await run(t,pair());
      if(!check.retry)return check;
    }
    const a=pose(), b=pose();
    if(options.otherKnee)b[25].x-=.12;
    if(options.swapSide)b[27].visibility=.25;
    if(options.otherLook)a[11].shirt=[0,0,240];
    const scaled=pair();
    if(options.third)scaled.push(pose(.45));
    scene.push(pair(),scaled,options.double?[flip(a),flip(b)]:[flip(a)],options.noBody?[]:[flip(b)]);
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

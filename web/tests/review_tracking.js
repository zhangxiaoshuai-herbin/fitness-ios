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
      return {...q,x:1-q.x};
    });
  }
  class Canvas {
    constructor(w,h){this.width=w;this.height=h;}
    getContext(){return {drawImage(){},getImageData(){},setTransform(...args){transforms.push(args);}};}
    transferToImageBitmap(){return {close(){}};}
  }
  const sandbox={importScripts(){},OffscreenCanvas:Canvas,ReviewTracking,
    self:{},detector:{detect(){assert.ok(scene.length,'unexpected extra inference');return {landmarks:scene.shift()};}},
    OutfitMatcher:{people(_,list){return list.map((p,i)=>torso(Math.round(p[11].x*400),100,p[11].shirt));}},
    RepCycles:{create(){return {add(t,p){samples.push([t,p]);}};}}};
  const worker=require('node:fs').readFileSync(require.resolve('../dist/review-worker.js'),'utf8');
  vm.runInNewContext(worker,sandbox);
  const image={width:400,height:300};
  async function run(time,poses,retryLast=false){
    scene.push(poses);
    return sandbox.run({type:'sample',image,time,retryLast});
  }
  async function trial(){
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
  const frame=[
    [[115,114,79],[[395,216,100],[440,203,100],[428,295,100],[447,294,100],[376,315,99],[429,324,27],[402,374,99],[452,360,52]]],
    [[87,69,52],[[406,254,100],[420,253,100],[390,305,100],[398,301,100],[369,324,97],[394,317,63],[392,355,98],[441,356,85]]],
    [[117,117,79],[[400,218,100],[448,209,100],[425,298,100],[450,296,100],[372,314,98],[443,319,35],[403,375,97],[453,358,60]]],
    [[77,66,47],[[413,249,100],[428,253,100],[395,302,100],[403,302,100],[368,326,98],[395,320,68],[392,360,97],[443,355,82]]],
    [[105,105,75],[[397,220,100],[438,212,100],[428,299,100],[451,298,100],[374,314,100],[427,323,87],[405,379,98],[453,363,95]]],
    [[109,108,77],[[397,217,100],[438,210,100],[427,296,100],[451,296,100],[381,326,100],[427,321,88],[403,376,99],[453,363,95]]]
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
  const [a,x,b,y,u,v]=waistViews();
  const prior=[a.pose,b.pose,u.pose];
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

'use strict';
// node --test web/tests/live_recheck.js
const test=require('node:test');
const assert=require('node:assert/strict');
const vm=require('node:vm');
const {readFileSync}=require('node:fs');
require('../dist/training-appearance.js');
require('../dist/review-tracking.js');
const cue={shirt:[101,99,70],shorts:[77,76,54]};
function pose(dx=0){
  const p=Array.from({length:33},()=>({x:.5+dx,y:.3,visibility:.99}));
  for(const s of [0,1]){
    p[11+s].y=.2;p[23+s].y=.46;p[25+s].y=.65;p[27+s].y=.86;
  }
  return p;
}
function worker(){
  let output;
  const samples=[];
  const ctx=vm.createContext({
    importScripts(){},self:{postMessage:data=>{output=data;}},
    detector:{detect:image=>({landmarks:image.poses})},
    OffscreenCanvas:class {
      getContext(){return {setTransform(){},resetTransform(){},drawImage(){},getImageData(){return {};},clearRect(){}};}
      transferToImageBitmap(){return {poses:[],close(){}};}
    },
    ReviewTracking,
    OutfitMatcher:{...OutfitMatcher,people:(_,poses)=>poses.map(p=>({
      ...cue, ...p.outfit,box:{x:p[23].x-.08,y:.2,width:.16,height:.66}
    }))},
    RepCycles:{live:()=>({returning:()=>true,observe(c,t){samples.push(t);return {token:c.token,complete:true};},reset(){samples.push(null);}})}
  });
  vm.runInContext(readFileSync(require.resolve('../dist/photo-worker.js'),'utf8'),ctx);
  async function send(clock,poses,options={}){
    output=null;
    await ctx.self.onmessage({data:{image:{poses,width:720,height:406,close(){}},check:cue,allowRetry:true,canRefresh:true,
      coach:{kind:'squat',token:3},clock,...options}});
    assert.ok(output && !output.failed,'unexpected worker error');
    return output;
  }
  return {send,samples};
}
async function active(){
  const w=worker();
  for(let i=1;i<=7;i++)assert.ok((await w.send(i/8,[pose()])).match);
  w.samples.length=0;
  return w;
}

test('only a fresh single pose can be observed after a discarded double',async()=>{
  const {send,samples}=await active();
  const r=await send(1,[pose(),pose(.003)]);
  assert.equal(r.refresh,true);
  assert.equal(r.match,null);assert.equal(r.coach,null);assert.deepEqual(samples,[]);
  const clean=await send(1.075,[pose()],{refresh:true,allowRetry:false});
  assert.ok(clean.match && clean.coach);
  assert.deepEqual(samples,[1.075]);
  assert.ok(!(await send(1.2,[pose(),pose()])).refresh,'another pair cannot extend the retry window');
});

test('no refresh on a different outfit, crossing, separated stance or an unverified start',async()=>{
  for(const change of ['shirt','ankle','knee','lane','extra','arm','opening','cold','weak','both-feet','lean']){
    const {send}=change==='cold'?worker():await active();
    const a=pose(),b=pose(change==='lane'?.2:0);
    if(change==='shirt')b.outfit={shirt:[200,50,78]};
    if(change==='ankle')b[28].x+=.02;
    if(change==='knee')b[25].x-=.02;
    if(change==='both-feet')for(const p of [a,b])p[28].x+=.025;
    if(change==='lean')for(const p of [a,b])for(const i of [11,12])p[i].x+=.07;
    if(change==='arm')b[16].x+=.04;
    if(change==='weak')b[23].visibility=.35;
    const r=await send(1,change==='extra'?[a,b,pose()]:[a,b],{canRefresh:change!=='opening'});
    assert.ok(!r.refresh && !r.match && !r.coach,change);
  }
});
test('a retry cannot bridge a stale clock, interruption, different wearer or second ambiguity',async()=>{
  for(const change of ['same','late','two','missing','moved','set','foot','outfit','unsolicited','wrong-kind']){
    const {send,samples}=await active();
    assert.ok((await send(1,[pose(),pose()])).refresh);
    const p=pose(change==='moved'?.12:0);
    if(change==='foot')p[27].x+=.03;
    if(change==='outfit')p.outfit={shorts:[230,60,50]};
    const options={refresh:change!=='unsolicited',allowRetry:false};
    if(change==='set')options.coach={kind:'squat',token:4};
    if(change==='wrong-kind')options.coach={kind:'pushup',token:3};
    const r=await send(change==='same'?1:change==='late'?1.09:1.075,
      change==='two'?[p,p]:change==='missing'?[]:[p],options);
    assert.ok(!r.refresh && !r.match && !r.coach,change);
    assert.deepEqual(samples,[null],change);
  }
});

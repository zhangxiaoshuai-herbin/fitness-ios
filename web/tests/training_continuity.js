'use strict';

// node --test web/tests/training_continuity.js
const {test} = require('node:test');
const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const vm = require('node:vm');
require('../dist/training-appearance.js');
const {reference, match, reconsider, verifyFlip} = globalThis.OutfitMatcher;

const cue = {shirt:[101,99,70], shorts:[77,76,54]};
const person = (x=.5) => ({...cue, box:{x, y:.2, width:.16, height:.35}});
const weak = {shirt:[102,102,69], shorts:[89,87,64], box:person().box};
const pose = x => Array.from({length:33}, (_,i) => ({x:x+(i%2)*.08,y:.2+i*.01,visibility:.99}));

test('weak evidence may request a retry but cannot select or match anyone', () => {
  assert.equal(reference([weak],0),null);
  assert.equal(match(cue,[weak]),null);
  assert.equal(match(cue,[person(),person()]),null);
  assert.equal(reference([person(),person()],1),null);
  assert.equal(match(cue,[person(.2),person(.7)]),null);
  assert.ok(reconsider(cue,[weak],[pose(.52)],1.77));
  assert.equal(reconsider(cue,[{...weak,shorts:null}],[pose(.52)],1.77),null);
  assert.equal(reconsider(cue,[],[],1.77),null);
});

test('changed wearer, missing shoulders or hips and partial bystanders force a stop', () => {
  const missing = pose(.5);
  missing[23].visibility = .01;
  assert.equal(reconsider(cue,[weak],[missing],1.77),null);
  assert.equal(reconsider(cue,[weak],[null],1.77),null);
  const different = {...person(),shirt:[208,120,44],shorts:[20,15,48]};
  assert.equal(reconsider(cue,[different],[pose(.5)],1.77),null);
  for (const other of [different,{...person(),shirt:null},{...person(),shorts:null}]) {
    assert.equal(reconsider(cue,[person(),other],[pose(.5),pose(.5)],1.77),null);
  }
});

test('different lanes or distinct limbs still fail on matching clothes', () => {
  assert.equal(reconsider(cue,[person(.2),person(.7)],[pose(.2),pose(.7)],1.77),null);
  assert.equal(reconsider(cue,[person(),person()],[pose(.5),pose(.7)],1.77),null);
  assert.equal(reconsider(cue,[person(),person(),person()],[pose(.5),pose(.5),pose(.5)],1.77),null);
});

test('near-duplicate skeleton requires a mirrored view with a single strong match in place', () => {
  const check = reconsider(cue,[person(.5),person(.51)],[pose(.5),pose(.51)],1.77);
  assert.equal(check.flip,true);
  assert.equal(verifyFlip(cue,[person(.34),person(.34)],check.box),false);
  assert.equal(verifyFlip(cue,[person(.21)],check.box),false);
  assert.equal(verifyFlip(cue,[],check.box),false);
  assert.equal(verifyFlip(cue,[person(.34)],check.box),true);
});

const source = readFileSync(require.resolve('../dist/training-photo.js'),'utf8');
const clear = {match:person().box,count:1};
const doubt = {match:null,count:1,retry:person().box};

// Drive the real UI state machine with deterministic capture and result times.
// No hardware, worker downloads, DOM dependencies or sleeps.
async function camera(owner='one',startFresh=false,tripod=null) {
  let now = 0, tick, worker;
  const timers = new Set(), nodes = new Map();
  const node = () => ({
    dataset:{}, style:{}, clientWidth:720, clientHeight:406, children:[],
    classList:new class extends Set {
      contains(name){return this.has(name);}
      remove(name){this.delete(name);}
      toggle(name,force=!this.has(name)){
        if(force)this.add(name);else this.delete(name);
        return force;
      }
    }(),
    setAttribute(){}, scrollIntoView(){}, getContext:()=>({
      drawImage(){},
      getImageData(x,y,w,h){
        const data=new Uint8ClampedArray(w*h*4);
        if(tripod?.motion)data.fill(255,0,32);
        return {width:w,height:h,data};
      }
    }),
    replaceChildren(...children){this.children=children;},
    append(child){this.children.push(child);}, querySelectorAll(){return this.children;}
  });
  function el(id) {
    if (!nodes.has(id)) nodes.set(id,node());
    return nodes.get(id);
  }
  const ctx = {
    document:{getElementById:el, createElement:node, addEventListener(){}}, window:{addEventListener(){}},
    OffscreenCanvas:class {}, createImageBitmap:async()=>({close(){}}),
    performance:{now:()=>now},
    MessageChannel:class {
      constructor(){this.port1={close(){}};this.port2=this.port1;}
    },
    Worker:class {
      constructor(){worker=this;}
      postMessage(data,transfer){
        if(data.opening){this.port=transfer[2];return;}
        this.last=data;this.sentAt=now;
      }
      terminate(){}
    },
    setTimeout(fn,ms){const timer={fn,at:now+ms};timers.add(timer);return timer;},
    clearTimeout(t){timers.delete(t);}, setInterval(fn){tick=fn;},clearInterval(){tick=null;}
  };
  const ui = vm.runInNewContext(source+'\nTrainingPhoto;',ctx);
  const input = {getVideoTracks:()=>[tripod?.track??{readyState:'live'}]};
  const video = {isConnected:true, srcObject:input, videoWidth:720, videoHeight:406, readyState:4, currentTime:1};
  if(tripod){
    video.getVideoPlaybackQuality=()=>({
      totalVideoFrames:Math.floor(now/60),
      droppedVideoFrames:tripod.stalled?Math.floor(now/60)-tripod.stalled:0
    });
    tripod.now=()=>now;
  }
  const row = el('training-photo'), action = el('photo-action');
  const station=tripod?{position:()=>tripod.key,confirmed:()=>true,repeatAllowed:()=>false,
    startTimed:()=>tripod.starts++}:{};
  const sync = (recording,reviewing=false) => ui.sync({video,input,owner,active:true,recording,reviewing,refresh(){},...station});
  sync(false);
  action.onclick();
  worker.onmessage({data:{ready:true}});
  now = 5001;
  tick();
  await new Promise(resolve=>setImmediate(resolve));
  assert.equal(worker.last.allowRetry,false);
  worker.onmessage({data:{solo:true,options:[{box:person().box,cue}]}});
  assert.equal(row.dataset.mode,'confirm');
  if(tripod)video.currentTime+=.1;
  action.onclick();
  async function frame(data,age=40,delay=0,beforeReply) {
    const timer = [...timers].sort((a,b)=>a.at-b.at)[0];
    timers.delete(timer);
    now = timer.at+delay;
    video.currentTime += .1;
    await timer.fn();
    now += age;
    beforeReply?.();
    worker.onmessage({data});
    if (row.dataset.matched==='no') assert.equal(el('photo-overlay').children.length,0);
    return row.dataset.matched;
  }
  if(!startFresh){
    assert.equal(await frame(clear),'no');
    assert.equal(worker.last.allowRetry,false);
    assert.equal(await frame(clear),'yes');
  }
  function record(id=owner,stream=input,paired=false) {
    const recorder = {state:'recording',stream};
    if(paired)recorder.addEventListener=()=>{};
    ui.beginRecording(recorder,id);
    sync(true);
    return recorder;
  }
  // Separate the camera clock from the worker reply. This lets a timer
  // actually fire during inference, which frame() above does not simulate.
  async function advance(ms){
    const end=now+ms;
    for(;;){
      const t=[...timers].sort((a,b)=>a.at-b.at)[0];
      if(!t || t.at>end)break;
      video.currentTime+=(t.at-now)/1000;now=t.at;
      timers.delete(t);await t.fn();
    }
    video.currentTime+=(end-now)/1000;now=end;
    await new Promise(resolve=>setImmediate(resolve));
  }
  function coach(){
    const events=[];
    let token=1;
    ctx.window.CoachVoice={query:()=>token && {token,kind:'squat'},feedback:(event,locked)=>events.push({event,locked})};
    const sent=[];
    worker.postMessage=data=>{sent.push(data);worker.last=data;};
    return {events,sent,change:value=>{token=value;}};
  }
  return {row,frame,worker,action,other:el('photo-secondary'),layer:el('photo-overlay'),verify:el('photo-verify'),ui,video,record,advance,coach,sync};
}

// Use the real sample and expiry timers, including the time spent waiting
// for the next frame. Only the worker response and camera pixels are fake.
async function tripodPreview(){
  const tripod={key:Symbol(),track:{readyState:'live',enabled:true},starts:0};
  const c=await camera('one',true,tripod);
  let last=c.worker.last;
  async function sample(){
    for(let i=0;i<20 && last===c.worker.last;i++)await c.advance(i?15:0);
    assert.notEqual(c.worker.last,last,'a new model input is required');
    last=c.worker.last;
    assert.ok(last.check);
    assert.equal(last.verifyPreview,true);
  }
  async function reply(age=934,extra={}){
    const ms=age-(tripod.now()-c.worker.sentAt);
    assert.ok(ms>=0);
    await c.advance(ms);
    c.worker.onmessage({data:{...clear,solo:true,inferenceMs:age-10,...extra}});
    assert.equal(tripod.starts,0,'a photo lock alone must never start the recorder');
    return c.row.dataset.matched;
  }
  return {...c,tripod,sample,reply};
}

test('slow first-shot identification needs two separate solo matches and fresh frames',async()=>{
  const {sample,reply,row,layer,advance}=await tripodPreview();
  await sample();
  assert.equal(await reply(),'no');
  assert.equal(layer.children.length,0);
  await sample();
  assert.equal(await reply(),'yes');
  assert.equal(layer.children.length,1);
  await sample();
  assert.equal(await reply(),'yes');
  // Even a successful match expires while a later job is still pending.
  await sample();
  await advance(1051);
  assert.equal(row.dataset.matched,'no');
  assert.equal(layer.children.length,0);
});

test('one sparse first preview is discarded and two new matching poses are required',async()=>{
  for(const change of ['same','shift','secondPerson','queue','motion','tooOld','clockFrozen','twice']){
    const {sample,reply,video,tripod,worker,advance,row}=await tripodPreview();
    const counter=video.getVideoPlaybackQuality;
    await sample();
    async function sparse(){
      const start=worker.sentAt,base=counter().totalVideoFrames;
      video.getVideoPlaybackQuality=()=>({totalVideoFrames:base+
        (change==='clockFrozen'?0:[245,530,800].filter(t=>tripod.now()-start>=t).length)});
      await advance(295);
      if(change==='motion')tripod.motion=true;
      await advance(310);
      tripod.motion=false;
      assert.equal(await reply(change==='tooOld'?1050:919,change==='queue'?{inferenceMs:600}:{}),'no',change);
      video.getVideoPlaybackQuality=counter;
    }
    await sparse();
    // Neither the old pose nor the photo counts as a fresh live observation.
    if(['queue','motion','tooOld','clockFrozen'].includes(change)){
      for(const expected of ['no','check']){
        await advance(225);
        worker.onmessage({data:{...clear,solo:true}});
        assert.equal(row.dataset.matched,expected,change);
      }
      continue;
    }
    await sample();
    if(change==='twice'){
      await sparse();
      await advance(120);
      assert.ok(!worker.last.verifyPreview);
      continue;
    }
    assert.equal(await reply(794),'no',change);
    await sample();
    const next=change==='shift'?{match:person(.63).box}:
      change==='secondPerson'?{count:2,match:null,crowded:true,solo:false}:{};
    assert.equal((await reply(735,next))==='yes',change==='same',change);
  }
});

test('a one-second inference can qualify twice without spending the expiry budget on a fixed delay',async()=>{
  for(const age of [900,1000]){
    const {sample,reply}=await tripodPreview();
    await sample();
    assert.equal(await reply(age),'no');
    await sample();
    assert.equal(await reply(age),'yes',String(age));
  }
});

test('a queued one-second inference cannot resurrect an expired preview or authorize the next frames',async()=>{
  const {sample,reply,row,layer,advance,worker}=await tripodPreview();
  await sample();
  assert.equal(await reply(),'no');
  await sample();
  assert.equal(await reply(),'yes');
  await sample();
  // The result itself took 1 s. Its short return trip (<150 ms) is
  // insufficient evidence when the user has already lost the green box.
  await advance(1051);
  assert.equal(row.dataset.matched,'no');
  worker.onmessage({data:{...clear,solo:true,inferenceMs:1000}});
  assert.equal(row.dataset.matched,'no');
  assert.equal(layer.children.length,0);
  for(const expected of ['no','check']){
    const prior=worker.last;
    await advance(250);
    assert.notEqual(worker.last,prior);
    assert.ok(!worker.last.verifyPreview);
    worker.onmessage({data:{...clear,solo:true}});
    assert.equal(row.dataset.matched,expected);
  }
});

test('slow first-shot checks reject a stale queue, delayed pixels or changed camera and wearer',async()=>{
  for(const change of ['queue','late','noElapsed','clockOnly','counterOnly','fewFrames','noCounter','motion',
      'position','track','resolution','crowd','partial','missing','retry','otherLane','record','review']){
    const {tripod,video,worker,record,sync,sample,reply,advance}=await tripodPreview();
    await sample();
    assert.equal(await reply(),'no',change);
    await sample();
    if(change==='fewFrames'){
      const base=Math.floor(worker.sentAt/60);
      video.getVideoPlaybackQuality=()=>({droppedVideoFrames:0,totalVideoFrames:
        base+[235,503,870].filter(ms=>tripod.now()-worker.sentAt>=ms).length});
    }
    await advance(310);
    if(change==='clockOnly')tripod.stalled=video.getVideoPlaybackQuality().totalVideoFrames;
    if(change==='counterOnly'){
      const pausedAt=video.currentTime;
      Object.defineProperty(video,'currentTime',{get:()=>pausedAt,set(){}});
    }
    if(change==='noCounter')delete video.getVideoPlaybackQuality;
    if(change==='motion')tripod.motion=true;
    if(change==='position')tripod.key=Symbol();
    if(change==='track')tripod.track={...tripod.track};
    if(change==='resolution')video.videoWidth=540;
    if(change==='record')record();
    if(change==='review')sync(false,true);
    await advance(240);
    tripod.motion=false;
    const extra={
      queue:{inferenceMs:784},noElapsed:{inferenceMs:null},
      crowd:{count:2,solo:false,crowded:true},partial:{crowded:true},
      missing:{match:null},retry:{retry:clear.match},otherLane:{match:person(.64).box}
    }[change];
    assert.notEqual(await reply(change==='late'?1050:934,extra),'yes',change);
  }
});

test('review yields live inference and requires fresh wearer checks on return',async()=>{
  for(const shifted of [false,true]){
    const {frame,advance,sync,coach,verify}=await camera();
    const {sent}=coach();
    sync(false,true);
    await advance(42000);
    assert.equal(sent.length,0);
    sync(false,false);
    const after=shifted?{match:person(.65).box,count:1}:clear;
    assert.equal(await frame(after),'no');
    assert.equal(await frame(after),shifted?'check':'yes');
    assert.equal(verify.hidden,!shifted);
  }
});

test('an in-flight result from before opening the review cannot restore a green box',async()=>{
  const {frame,sync}=await camera();
  assert.equal(await frame(clear,40,0,()=>{sync(false,true);sync(false,false);}), 'no');
  assert.equal(await frame(clear,40,10),'no');
  assert.equal(await frame(clear),'yes');
});

test('two fresh solo checks can qualify only the exact in-memory opening',async()=>{
  for(const scenario of ['solo','no proof','shift','second person','late crowd','wrong owner','stopped']){
    const {ui,record,worker,advance}=await camera();
    const current=record('one',undefined,true);
    await advance(90);
    worker.onmessage({data:clear});
    await advance(390);
    if(scenario==='second person')worker.onmessage({data:{...clear,count:2}});
    if(scenario==='stopped')current.state='inactive';
    const pair={first:person().box,second:person(scenario==='shift'?.7:.503).box};
    worker.port.onmessage({data:scenario==='no proof'?null:pair});
    if(scenario==='late crowd')worker.onmessage({data:{...clear,count:2}});
    const hint=ui.takeHint(current,scenario==='wrong owner'?'other':'one');
    if(scenario==='wrong owner')assert.equal(hint,null);
    else {
      assert.ok(hint,scenario);
      assert.equal(hint.subjectHintMs,65);
      assert.equal(ui.verifiedOpening(JSON.parse(JSON.stringify(hint))),false);
      assert.deepEqual(Object.keys(hint).sort(),['owner','subjectHint','subjectHintMs']);
    }
    assert.equal(ui.verifiedOpening(hint),scenario==='solo',scenario);
    assert.equal(ui.takeHint(current,'one'),null);
  }
});

test('only the photo used for this recording can authorize direct analysis',async()=>{
  for(const scenario of ['close','release','workout change','unlock in camera','retake']){
    const {ui,record,advance,worker,sync,action,other}=await camera();
    const current=record('one',undefined,true);
    await advance(90);
    worker.onmessage({data:clear});
    await advance(390);
    worker.port.onmessage({data:{first:person().box,second:person(.503).box}});
    const hint=ui.takeHint(current,'one');
    assert.equal(ui.verifiedOpening(hint),true);
    const lock=ui.lockFor('one');
    assert.equal(typeof lock,'symbol');
    assert.equal(ui.lockFor('another'),null);
    sync(false);
    if(scenario==='close')ui.close();
    if(scenario==='release')ui.release();
    if(scenario==='workout change')ui.checkWorkout('different');
    if(scenario==='unlock in camera')other.onclick();
    if(scenario==='retake')action.onclick();
    assert.equal(ui.verifiedOpening(hint),scenario==='close',scenario);
    assert.equal(ui.lockFor('one'),scenario==='close'?lock:null,scenario);
    assert.equal(hint.owner,'one');
  }
});

test('an outfit elsewhere or a disappearance before the first green box needs approval',async()=>{
  const other={match:person(.61).box,count:1};
  for(const first of [other,{match:null,count:0},{match:null,count:2},clear]){
    const {frame,verify,record,ui,worker}=await camera('one',true);
    assert.equal(await frame(first),'no');
    const second=first===clear?{match:person(.59).box,count:1}:other;
    assert.notEqual(await frame(second),'yes');
    assert.equal(await frame(second),'check');
    assert.equal(verify.hidden,false);
    const rec=record();
    assert.equal(await frame(second),'check');
    assert.equal(worker.last.allowRetry,false);
    assert.equal(ui.takeHint(rec,'one'),null);
  }
});
test('confirm only the box actually shown, on a post-tap frame',async()=>{
  const {frame,verify}=await camera('one',true);
  const left={match:person(.39).box,count:1};
  await frame(left);
  assert.equal(await frame(left),'check');
  assert.equal(await frame(left,40,0,()=>verify.onclick()),'check');
  assert.equal(verify.hidden,true);
  assert.equal(await frame(clear),'no');
  assert.equal(await frame(clear),'check');
  assert.equal(verify.hidden,false);
  verify.onclick();
  assert.equal(await frame(clear),'yes');
});
const shifted={match:person(.37).box,count:1};
async function yellow(){
  const c=await camera('one',true);
  assert.equal(await c.frame(shifted),'no');
  assert.equal(await c.frame(shifted),'check');
  assert.equal(c.verify.hidden,false);
  return c;
}

test('one tap survives a slow in-flight preview, but only the next live image can approve',async()=>{
  const {row,advance,worker,verify,coach}=await yellow();
  const {sent}=coach();
  await advance(215);
  assert.equal(sent.length,1);
  verify.onclick();
  await advance(640);
  worker.onmessage({data:shifted});
  assert.equal(row.dataset.matched,'check');
  assert.equal(verify.hidden,true);
  await advance(100);
  assert.equal(sent.length,2);
  await advance(530);
  worker.onmessage({data:shifted});
  assert.equal(row.dataset.matched,'yes');
  assert.equal(verify.hidden,true);
});

test('a late approval cannot cross a lane, crowd, stalled camera, recording or stale reply',async()=>{
  for(const event of ['before','after','bystander','stall','late','record','resolution','empty','rewind']){
    const {row,advance,worker,verify,video,record,coach}=await yellow();
    const {sent}=coach();
    await advance(215);
    verify.onclick();
    await advance(640);
    worker.onmessage({data:event==='before'?clear:shifted});
    if(event==='record')record();
    if(event==='resolution')video.videoWidth=500;
    if(event==='stall')video.paused=true;
    if(event==='rewind')video.currentTime=0;
    await advance(100);
    await advance(event==='late'?940:530);
    if(sent.length===2){
      const result=event==='after'?clear:event==='bystander'?{...shifted,count:2}:
        event==='empty'?{count:0,match:null}:shifted;
      worker.onmessage({data:result});
    }
    assert.notEqual(row.dataset.matched,'yes',event);
  }
});

test('a late solo preview can only veto the tap, a new frame must make the decision',async()=>{
  // The yellow overlay expires during the first inference. Its image must
  // still be cleared, even though the user tapped more recently.
  const {row,advance,worker,verify,layer,coach}=await yellow();
  const {sent}=coach();
  await advance(480);
  verify.onclick();
  await advance(806); // preview captured at 205 ms, reply age 1081 ms
  assert.equal(row.dataset.matched,'no');
  assert.equal(layer.children.length,0);
  worker.onmessage({data:shifted});
  assert.equal(row.dataset.matched,'no');
  assert.equal(verify.hidden,true);
  assert.equal(layer.children.length,0);
  await advance(50);
  assert.equal(sent.length,2);
  await advance(640);
  worker.onmessage({data:shifted});
  assert.equal(row.dataset.matched,'yes');
});

test('a slow first post-tap reply may request one fresh picture within the original capture window',async()=>{
  const {row,advance,worker,verify,coach}=await yellow();
  const {sent}=coach();
  verify.onclick();
  await advance(958);
  worker.onmessage({data:shifted});
  assert.equal(row.dataset.matched,'no');
  assert.equal(verify.hidden,true);
  await advance(50);
  assert.equal(sent.length,2);
  await advance(640);
  worker.onmessage({data:shifted});
  assert.equal(row.dataset.matched,'yes');
});

test('late solo recovery never crosses a stale second reply, motion, crowd, interruption or expiry',async()=>{
  for(const event of ['moved','other','empty','crowd','ambiguous','changed','interrupt','paused','rewound','record','review','expired','stale','stop']){
    const {row,advance,worker,verify,coach,video,sync,ui}=await yellow();
    const {sent}=coach();
    verify.onclick();
    await advance(event==='expired'?1070:958);
    worker.onmessage({data:event==='other'?clear:event==='empty'?{match:null,count:0}:
      event==='crowd'?{...shifted,count:2}:event==='ambiguous'?{...shifted,retry:shifted.match}:shifted});
    assert.notEqual(row.dataset.matched,'yes',event);
    if(event==='changed')video.videoWidth=600;
    if(event==='paused')video.paused=true;
    if(event==='interrupt')video.readyState=1;
    if(event==='rewound')video.currentTime=0;
    if(event==='record')sync(true);
    if(event==='review')sync(false,true);
    if(event==='stop')ui.close();
    await advance(100);
    if(event==='review')sync(false,false);
    if(event==='record')sync(false);
    if(event==='changed')video.videoWidth=720;
    if(event==='paused')video.paused=false;
    if(event==='interrupt')video.readyState=4;
    if(event==='rewound')video.currentTime=3;
    await advance(event==='stale'?900:170);
    if(sent.length>=2)worker.onmessage({data:event==='moved'?clear:shifted});
    assert.notEqual(row.dataset.matched,'yes',event);
    if(event==='stop')continue;
    const n=sent.length;
    await advance(320);
    if(sent.length>n)worker.onmessage({data:shifted});
    assert.notEqual(row.dataset.matched,'yes',event);
  }
});

test('when idle, a tap requests the first new frame without waiting for the normal preview cadence',async()=>{
  const {row,advance,worker,verify,coach}=await yellow();
  const {sent}=coach();
  verify.onclick();
  await advance(90);
  assert.equal(sent.length,1);
  worker.onmessage({data:shifted});
  assert.equal(row.dataset.matched,'yes');
});

test('moving down is not a lane change, a sudden sideways jump stops voice and opening hints',async()=>{
  const {frame,record,ui,coach}=await camera();
  assert.equal(await frame({...clear,match:{...person().box,y:.32}}),'yes');
  const {events}=coach();
  const rec=record();
  const moved={...clear,match:person(.59).box};
  assert.equal(await frame(moved),'no');
  assert.equal(await frame(moved),'check');
  assert.deepEqual(events.map(e=>e.locked),[false,false]);
  assert.equal(ui.takeHint(rec,'one'),null);
});
test('small position changes in the same lane do not add a confirmation',async()=>{
  const {frame}=await camera('one',true);
  assert.equal(await frame({match:person(.51).box,count:1}),'no');
  assert.equal(await frame({match:person(.52).box,count:1}),'yes');
});

test('hide immediately, then require two new nearby strict single-person frames', async () => {
  const {frame,worker} = await camera();
  assert.equal(await frame(doubt),'no');
  assert.equal(worker.last.allowRetry,true);
  assert.equal(await frame(clear),'no');
  assert.equal(worker.last.allowRetry,false);
  assert.equal(await frame(clear),'yes');
  assert.equal(worker.last.allowRetry,false);
});

test('stale, missing, repeated, replaced or crowded observations cannot silently reopen green', async () => {
  for (const scenario of [
    [[doubt,190]], [[doubt,30,200]], [[doubt,150],[clear,140],[clear,120]],
    [[doubt],[doubt]], [[doubt],[{match:null,count:0}]], [[doubt],[{...clear,count:2}]],
    [[doubt],[{match:person(.2).box,count:1}]], [[doubt],[clear],[{match:null,count:0}]],
    [[{match:null,count:2}]], [[{match:null,count:0}]]
  ]) {
    const {frame,verify} = await camera();
    for (const probe of scenario) assert.notEqual(await frame(...probe),'yes');
    assert.notEqual(await frame(clear),'yes');
    assert.equal(await frame(clear),'check');
    assert.equal(verify.hidden,false);
    verify.onclick();
    assert.equal(await frame(clear),'yes');
  }
});

test('a separate recognized bystander disables leniency on the next observation', async () => {
  const {frame,worker} = await camera();
  assert.equal(await frame({...clear,count:2}),'yes');
  assert.equal(await frame(doubt),'no');
  assert.equal(worker.last.allowRetry,false);
  assert.equal(await frame(clear),'no');
  assert.equal(await frame(clear),'check');
});

test('opening coordinates are one-use, scoped to the actual recorder, and never include appearance', async () => {
  for (const count of [1,2]) {
    const {record,frame,ui} = await camera();
    await frame({...clear,count});
    const current = record();
    const other = {...current};
    const box = {...person(.507).box, extra:'must not survive'};
    assert.equal(await frame({count,match:box}),'yes');
    assert.equal(ui.takeHint(other,'one'),null);
    await frame({match:null,count:0}); // Only a suggestion for the first instant, never for the entire clip.
    ui.release();
    const hint = ui.takeHint(current,'one');
    assert.deepEqual(Object.keys(hint).sort(),['owner','subjectHint','subjectHintMs']);
    assert.deepEqual({...hint.subjectHint},person(.507).box);
    assert.ok(hint.subjectHintMs>0 && hint.subjectHintMs<=1000);
    assert.equal(ui.takeHint(current,'one'),null);
  }
});

test('a preview sampled before recording cannot stand in for a new recorded frame', async () => {
  for (const fresh of [false,true]) {
    const {record,frame,ui} = await camera();
    let current;
    await frame(clear,40,0,()=>{current=record();});
    if (fresh) await frame({count:1,match:person(.509).box});
    current.state='inactive';
    const hint=ui.takeHint(current,'one');
    if (fresh) assert.deepEqual({...hint.subjectHint},person(.509).box);
    else assert.equal(hint,null);
  }
});

test('a stale owner, stream, source resolution or unconfirmed opening never creates a saved hint', async () => {
  for (const scenario of ['no-owner','changed-owner','other-stream','lost','yellow','uncertain','late',
      'old-result','resolution','count','stopped','side-step','cross-tab']) {
    const {record,frame,ui,video} = await camera(scenario==='no-owner'?null:'one');
    if (scenario==='yellow') {
      await frame({match:null,count:0});
      await frame(clear);
      assert.equal(await frame(clear),'check');
    }
    const actual = record(scenario==='changed-owner'?'two':'one',scenario==='other-stream'?{}:undefined);
    if (scenario==='resolution') video.videoWidth=480;
    if (scenario==='stopped') actual.state='inactive';
    if (scenario==='lost') await frame({match:null,count:0});
    else if (scenario==='uncertain') await frame(doubt);
    else if (scenario==='count') await frame({...clear,count:2});
    else if (scenario==='side-step') await frame({match:person(.58).box,count:1});
    else await frame(clear,scenario==='old-result'?500:40,scenario==='late'?900:0);
    await frame(clear);
    await frame(clear);
    if (scenario==='cross-tab') assert.equal(ui.takeHint(actual,'two'),null);
    assert.equal(ui.takeHint(actual,'one'),null,scenario);
  }
});

test('a slow preview spanning start requires both that exact match and a separate recorded match', async () => {
  for (const scenario of ['both','preview only','late','crowd','wrong person','moved after','missing after']) {
    const {record,frame,ui} = await camera();
    let current;
    const preview = scenario==='crowd'?{...clear,count:2}:
      scenario==='wrong person'?{match:person(.7).box,count:1}:clear;
    // Previous completed sample is over 370 ms old when the button is pressed.
    await frame(preview,scenario==='late'?400:180,0,()=>{current=record();});
    if(scenario!=='preview only') {
      const match = scenario==='missing after'?null:person(scenario==='moved after'?.57:.507).box;
      await frame({count:1,match});
    }
    const hint=ui.takeHint(current,'one');
    if(scenario==='both'){
      assert.deepEqual({...hint.subjectHint},person(.507).box);
      assert.ok(hint.subjectHintMs>0);
    }else assert.equal(hint,null,scenario);
  }
});

test('a busy coach keeps one real camera timestamp without overlapping worker jobs',async()=>{
  const {coach,advance,record,worker}=await camera();
  const {events,sent}=coach();
  record();
  await advance(65);
  assert.equal(sent.length,1);
  await advance(250);
  assert.equal(sent.length,1);
  worker.onmessage({data:clear});
  await advance(0);
  assert.equal(events.length,1);
  assert.equal(events[0].locked,true);
  assert.equal(sent.length,2);
  assert.ok(Math.abs(sent[1].clock-sent[0].clock-.145)<1e-6);
  assert.equal(sent[1].coach.token,1);
  await advance(75);
  worker.onmessage({data:clear});
  await advance(0);
  assert.equal(sent.length,3);
  assert.ok(Math.abs(sent[2].clock-sent[1].clock-.145)<1e-6);
  await advance(40);
  worker.onmessage({data:clear});
  await advance(20);
  assert.equal(sent.length,3);
  await advance(45);
  assert.equal(sent.length,4);
  for(let i=1;i<sent.length;i++)assert.ok(sent[i].clock-sent[i-1].clock<=.21);
});

test('a buffered frame never survives loss, another set, shutdown, or a stale result',async()=>{
  for(const why of ['unclear','two','far','late','off','new','stop','resize','paused','hidden','release']){
    const {coach,advance,worker,video,record,sync,ui}=await camera();
    const {sent,change}=coach();
    record();
    await advance(65);
    await advance(why==='late'?350:250);
    if(why==='off')change(null);
    if(why==='new')change(2);
    if(why==='stop')sync(false);
    if(why==='resize')video.videoWidth=640;
    if(why==='paused')video.paused=true;
    if(why==='hidden')video.isConnected=false;
    if(why==='release')ui.release();
    const data=why==='unclear'?doubt:why==='two'?{...clear,count:2}:
      why==='far'?{match:person(.79).box,count:1}:clear;
    worker.onmessage({data});
    await advance(0);
    assert.equal(sent.length,1,why);
  }
});

test('a discarded double requests exactly one new camera frame with no match or cue in between',async()=>{
  for(const change of ['fresh','off','new','pause','late','repeat','resize','duplicate']){
    const {coach,advance,worker,record,video,row,layer}=await camera();
    const {sent,events,change:set}=coach();
    record();
    await advance(65);
    assert.equal(sent[0].canRefresh,false);
    await advance(70);
    worker.onmessage({data:{...clear,returning:true}});
    await advance(28);
    assert.equal(sent.length,2);
    assert.equal(sent[1].canRefresh,true);
    await advance(75);
    if(change==='duplicate')video.currentTime=sent[1].clock;
    worker.onmessage({data:{count:2,refresh:true,match:null}});
    await advance(0);
    assert.equal(row.dataset.matched,'no');
    assert.equal(layer.children.length,0);
    assert.equal(events.at(-1).locked,false);
    if(change==='duplicate'){
      assert.equal(sent.length,2);
      continue;
    }
    assert.equal(sent.length,3);
    assert.ok(sent[2].clock>sent[1].clock && sent[2].clock-sent[0].clock<=.21);
    assert.equal(sent[2].refresh,true);
    assert.equal(sent[2].allowRetry,false);
    if(change==='off')set(null);
    if(change==='new')set(2);
    if(change==='pause')video.paused=true;
    if(change==='resize')video.videoWidth=640;
    await advance(change==='late'?195:70);
    worker.onmessage({data:change==='repeat'?{count:2,refresh:true,match:null}:
      {...clear,coach:{complete:true,token:1}}});
    await advance(0);
    assert.equal(sent.length,3);
    assert.equal(events.at(-1).locked,change==='fresh',change);
    assert.equal(row.dataset.matched==='yes',change==='fresh',change);
  }
});

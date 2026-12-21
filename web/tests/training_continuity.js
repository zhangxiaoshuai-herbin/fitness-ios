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
async function camera(owner='one') {
  let now = 0, tick, worker;
  const timers = new Set(), nodes = new Map();
  const node = () => ({
    dataset:{}, style:{}, clientWidth:720, clientHeight:406, children:[],
    classList:{add(){},remove(){}}, setAttribute(){}, scrollIntoView(){}, getContext:()=>({drawImage(){}}),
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
    Worker:class {
      constructor(){worker=this;}
      postMessage(data){this.last=data;}
      terminate(){}
    },
    setTimeout(fn,ms){const timer={fn,at:now+ms};timers.add(timer);return timer;},
    clearTimeout(t){timers.delete(t);}, setInterval(fn){tick=fn;},clearInterval(){tick=null;}
  };
  const ui = vm.runInNewContext(source+'\nTrainingPhoto;',ctx);
  const input = {getVideoTracks:()=>[{readyState:'live'}]};
  const video = {isConnected:true, srcObject:input, videoWidth:720, videoHeight:406, readyState:4, currentTime:1};
  const row = el('training-photo'), action = el('photo-action');
  const sync = recording => ui.sync({video,input,owner,active:true,recording,refresh(){}});
  sync(false);
  action.onclick();
  worker.onmessage({data:{ready:true}});
  now = 5001;
  tick();
  await new Promise(resolve=>setImmediate(resolve));
  assert.equal(worker.last.allowRetry,false);
  worker.onmessage({data:{options:[{box:person().box,cue}]}});
  assert.equal(row.dataset.mode,'confirm');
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
  assert.equal(await frame(clear),'no');
  assert.equal(worker.last.allowRetry,false);
  assert.equal(await frame(clear),'yes');
  function record(id=owner,stream=input) {
    const recorder = {state:'recording',stream};
    ui.beginRecording(recorder,id);
    sync(true);
    return recorder;
  }
  return {frame,worker,verify:el('photo-verify'),ui,video,record};
}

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

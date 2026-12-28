'use strict';

// Run with node --test web/tests/free_alignment.js.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const source = fs.readFileSync(path.join(__dirname, '../dist/alignment.js'), 'utf8');
const width = 192, height = 144;

// Synthetic pixels are already in the coordinate space of the 4:3 thumbnail.
function scene({dx=0, dy=0, person=0, left=true, right=true, light=0, blur=false} = {}) {
  const gray = new Uint8ClampedArray(width * height).fill(42 + light);
  function box(x, y, w, h, shade) {
    for (let row=y; row<y+h; row++) gray.fill(shade + light, row*width+x, row*width+x+w);
  }
  for (const x of [22, 157]) {
    if (x < 96 ? !left : !right) continue;
    for (const y of [29, 96]) {
      box(x+dx, y+dy, 4, 19, 209);
      box(x+dx, y+dy, 15, 4, 209);
    }
  }
  // The middle changes on each frame, even with a stationary tripod.
  box(59 + person % 39, 15 + person % 19, 39, 85, 155);
  if (blur) {
    for (const stride of [1, width]) {
      const input = gray.slice();
      for (let y=5; y<height-5; y++) for (let x=5; x<width-5; x++) {
        const k = y*width+x;
        let sum = 0;
        for (let d=-5; d<=5; d++) sum += input[k+d*stride];
        gray[k] = sum/11;
      }
    }
  }
  return gray;
}

function camera() {
  let now = 0, presented = 0;
  const track = {readyState:'live', enabled:true, muted:false};
  const video = {readyState:4, videoWidth:1280, videoHeight:720, paused:false, ended:false, currentTime:0,
    srcObject:{getVideoTracks:() => [track]},
    getVideoPlaybackQuality:() => ({totalVideoFrames:presented, droppedVideoFrames:0})};
  const context = {
    drawImage(input, ...crop) { this.crop = crop; this.frame = input.frame; },
    getImageData() {
      if (video.readError) throw new Error('Unavailable camera frame');
      const data = new Uint8ClampedArray(width * height * 4);
      for (let i=0; i<this.frame.length; i++) data.fill(this.frame[i], i*4, i*4+3);
      return {data};
    }
  };
  const window = {}, document = {createElement:() => ({getContext:() => context})};
  vm.runInNewContext(source, {window, document, performance:{now:() => now}});
  const gate = window.FitnessAlignment.create();
  function tick(frame = scene(), {ms=180, clock=true, fresh=true} = {}) {
    now += ms;
    video.frame = frame;
    if (clock) video.currentTime += ms/1000;
    if (fresh) presented++;
    return gate.sampleFree(video);
  }
  function lock() {
    let state;
    for (let i=0; i<8; i++) state = tick(scene({person:i*7}));
    assert.equal(state.code, 'ready', state.message);
  }
  function pause(ms){now+=ms;video.currentTime+=ms/1000;presented+=20;}
  return {gate, tick, lock, video, track, context, pause};
}

test('moving center and small exposure changes do not affect stable sides of the 4:3 crop', () => {
  const {tick, context} = camera();
  let prior = 0;
  for (let i=0; i<8; i++) {
    const state = tick(scene({person:i*11, light:i*2, dx:i%2}));
    assert.equal(state.ready, i === 7);
    assert.ok(state.progress >= prior && state.progress <= 1);
    prior = state.progress;
  }
  assert.equal(prior, 1);
  assert.deepEqual(context.crop, [160, 0, 960, 720, 0, 0, 192, 144]);
});

test('black, blank, blurred and one-sided scenes cannot unlock even when the center moves', () => {
  for (const frame of [new Uint8Array(width*height), new Uint8Array(width*height).fill(160),
                       scene({left:false}), scene({right:false}), scene({blur:true})]) {
    const {tick} = camera();
    for (let i=0; i<10; i++) assert.equal(tick(frame).code, 'edges');
  }
  const {tick} = camera();
  for (let i=0; i<10; i++) assert.equal(tick(scene({left:false, right:false, person:i*9})).ready, false);
});

test('tell the athlete which side still needs a visible background', () => {
  const {tick} = camera();
  assert.match(tick(scene({left:false})).message, /左侧缺少参照/);
  assert.match(tick(scene({right:false})).message, /右侧缺少参照/);
  assert.match(tick(scene({left:false,right:false})).message, /两侧缺少参照/);
});

test('independent moving patterns on the two sides cannot mimic a stable camera', () => {
  const {tick, lock} = camera();
  lock();
  const left = scene({dx:1}), right = scene({dx:-1});
  for (let y=0; y<height; y++) {
    const mid=y*width+width/2;
    left.set(right.subarray(mid,mid+width/2),mid);
  }
  assert.equal(tick(left).code,'retap');
});

test('movement resets the hold and cumulative drift cannot follow a moving tripod', () => {
  const {tick} = camera();
  for (let i=0; i<12; i++) assert.equal(tick(scene({dx:i%2 ? 5 : 0})).ready, false);
  for (let i=0; i<8; i++) assert.equal(tick(scene({dy:i})).ready, false);
  for (let i=0; i<8; i++) tick(scene({dy:7}));
  assert.equal(tick(scene({dy:7})).ready, true);
  assert.equal(tick(scene({dy:1})).code, 'retap');
});

test('duplicate times or a frozen presentation counter cannot complete or maintain a lock', () => {
  for (const pause of [{clock:false}, {fresh:false}]) {
    const {tick, lock, gate} = camera();
    tick();
    for (let i=0; i<10; i++) assert.equal(tick(scene(), pause).ready, false);
    gate.reset();
    lock();
    tick(scene(), pause);
    tick(scene(), pause);
    assert.equal(tick(scene(), pause).code, 'retap');
    assert.equal(tick().code, 'retap');
  }
  const withoutCounter = camera();
  delete withoutCounter.video.getVideoPlaybackQuality;
  withoutCounter.lock();
  assert.equal(withoutCounter.tick(scene(), {ms:900}).code, 'retap');
});

test('replacing a source, track or resolution before lock starts a fresh hold', () => {
  for (const change of [v => { v.srcObject = {}; }, v => { v.videoWidth = 960; },
                        v => { const track = {}; v.srcObject.getVideoTracks = () => [track]; }]) {
    const {tick, video} = camera();
    for (let i=0; i<7; i++) tick();
    change(video);
    const state = tick();
    assert.equal(state.ready, false);
    assert.equal(state.progress, 0);
  }
});

test('losing a confirmed view requires a reset even after the original picture returns', () => {
  for (const frame of [scene({dx:6}), scene({blur:true}), new Uint8Array(width*height)]) {
    const {tick, lock, gate} = camera();
    lock();
    assert.equal(tick(frame).code, 'retap');
    assert.equal(tick().code, 'retap');
    gate.reset();
    assert.equal(tick().progress, 0);
    lock();
  }
  for (const change of [v => { v.srcObject = {}; }, v => { v.videoHeight = 480; },
                        v => { v.srcObject.getVideoTracks = () => [{}]; }, v => { v.paused = true; },
                        v => { v.currentTime = 0; }, v => { v.readError = true; },
                        v => { v.srcObject.getVideoTracks()[0].muted = true; }]) {
    const {tick, lock, video} = camera();
    lock();
    change(video);
    assert.equal(tick().code, 'retap');
  }
});

test('returning from a slow review waits for new pixels and checks the old background',()=>{
  for(const change of ['same','moved','source','freeze','timeout']){
    const {gate,lock,tick,video,pause}=camera();
    lock();
    pause(change==='timeout'?186000:40000);
    assert.equal(gate.resume(video),change!=='timeout');
    if(change==='source')video.srcObject={};
    assert.equal(tick(scene(),{fresh:false,clock:false}).ready,false);
    const next=tick(scene({dx:change==='moved'?8:0}),{fresh:change!=='freeze'});
    assert.equal(next.ready,change==='same',change);
    if(change==='freeze')assert.equal(tick(scene(),{fresh:false}).ready,false);
  }
});

test('reuse needs a fresh, unchanged camera and never trusts a frozen frame',()=>{
  const {gate,lock,tick,video}=camera();
  lock();
  gate.resume();
  assert.ok(tick(scene(),{ms:30000}).ready);
  gate.resume();
  assert.equal(tick(scene({dx:8}),{ms:30000}).ready,false);
  gate.reset();
  lock();
  gate.resume();
  assert.equal(tick(scene(),{ms:30000,fresh:false}).ready,false);
  gate.reset();
  lock();
  gate.resume();
  video.srcObject={};
  assert.equal(tick().ready,false);
});

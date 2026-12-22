'use strict';
const {test} = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const path = require('node:path');

function setup() {
  const listeners = {};
  const window = {addEventListener(type,handler){listeners[type]=handler;}};
  const frames = [];
  const controller = new AbortController();
  const canvas = {getContext:()=>({drawImage(v){canvas.pts = v.currentTime;}})};
  const video = {
    muted:true, currentTime:0, paused:true,
    play() { this.paused=false; return Promise.resolve(); },
    pause() { this.paused=true; },
    requestVideoFrameCallback(fn) { this.cb=fn; return 1; },
    cancelVideoFrameCallback() { this.cb=null; },
    show(t) {
      assert.ok(!this.paused && this.cb);
      this.currentTime=t;
      this.cb(0,{mediaTime:t});
    }
  };
  const createImageBitmap = () => {
    const image={time:canvas.pts, closed:false, close(){this.closed=true;}};
    frames.push(image);
    return Promise.resolve(image);
  };
  vm.runInNewContext(fs.readFileSync(path.join(__dirname,'../android.js'),'utf8'),
    {window,createImageBitmap,setTimeout,clearTimeout});
  return {video,frames,controller,listeners,headset:window.trainingHeadset,open:(end=10)=>window.trainingSequence(video,canvas,end,controller.signal)};
}

test('holds at most three prefetched samples, in chronological order',async()=>{
  const {video,frames,open,controller}=setup();
  const read=open();
  const first=read(.125);
  for (const t of [.041,.083,.125,.25,.375,.5]) video.show(t);
  assert.equal((await first).time,.125);
  assert.equal(frames.length,4);
  assert.ok(video.paused);
  assert.equal((await read(.25)).time,.25);
  assert.equal((await read(.375)).time,.375);
  assert.ok(!video.paused);
  controller.abort();
  await Promise.resolve();
  assert.ok(video.paused && frames[3].closed);
  assert.ok(!frames[2].closed);
});

test('skipped sample asks for a seek without accepting a late frame',async()=>{
  const {video,frames,open}=setup();
  const read=open(.37);
  const first=read(.125);
  video.show(.18);
  assert.equal(await first,null);
  assert.ok(video.paused && !frames.length);
  video.currentTime=.125;
  const second=read(.25);
  video.show(.25);
  assert.equal((await second).time,.25);
  assert.ok(video.paused);
});

test('identity retry discards frames already read for later times',async()=>{
  const {video,frames,open}=setup();
  const read=open();
  const first=read(.125);
  video.show(.125);
  video.show(.25);
  await first;
  const stale=video.cb;
  assert.equal(await read(.125+1/24),null);
  stale(1,{mediaTime:.375});
  assert.ok(video.paused && frames[1].closed && frames.length===2);
});

test('stopping a review cancels an outstanding read',async()=>{
  const {video,controller,open}=setup();
  const read=open();
  const pending=read(.125);
  controller.abort();
  assert.equal(await pending,null);
  assert.ok(video.paused && !video.cb);
  assert.equal(await read(.25),null);
});

test('no playback for unmuted or unsupported sources, blocked play falls back',async()=>{
  const {video,open}=setup();
  video.muted=false;
  assert.equal(open(),undefined);
  video.muted=true;
  video.play=async()=>{throw Error('denied');};
  const read=open();
  assert.equal(await read(.125),null);
  assert.ok(video.paused && !video.cb);
  video.requestVideoFrameCallback=undefined;
  assert.equal(open(),undefined);
});

test('only accept the native headset channel and forward its status',()=>{
  const {headset,listeners}=setup();
  const log=[];
  const port={start(){log.push('start');},postMessage(id){log.push(id);},close(){log.push('close');}};
  headset.listen(id=>log.push(id));
  const msg={data:'training-headset',source:null,ports:[port]};
  listeners.message({...msg,source:{}});
  listeners.message({...msg,data:'bad'});
  listeners.message({...msg,ports:[]});
  assert.equal(headset.available(),false);
  headset.send('on');
  listeners.message(msg);
  assert.equal(headset.available(),true);
  headset.send('on');
  port.onmessage({data:'disconnected'});
  listeners.message(msg);
  assert.deepEqual(log,['error','start','on','disconnected','close','start']);
});

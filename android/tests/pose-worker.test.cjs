'use strict';
const {test} = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const path = require('node:path');

const script = fs.readFileSync(path.join(__dirname,'../../web/dist/review-worker.js'),'utf8');

async function worker(response) {
  const state = {native:0, fallback:0, loaded:0, released:0};
  const pixels = {width:2,height:1,data:new Uint8ClampedArray([255,0,0,255,0,0,255,255])};
  const image = {};
  const port = {
    postMessage(packet) {
      state.native++;
      const header = new DataView(packet);
      assert.equal(header.getInt32(4,true),2);
      assert.equal(header.getInt32(8,true),1);
      assert.deepEqual([...new Uint8Array(packet,12)],[...pixels.data]);
      if (response !== undefined) this.onmessage({data:response});
    },
    close(){state.released++;}
  };
  const scope = vm.createContext({
    self:{postMessage(data){assert.ok(data.ready);}},
    importScripts(){},
    setTimeout:fn=>setTimeout(fn,10), clearTimeout,
    async prepare(min) {assert.equal(min,.5);state.loaded++;},
    detector:{detect(frame) {
      assert.equal(frame,image);
      state.fallback++;
      return {landmarks:['local']};
    }}
  });
  vm.runInContext(script,scope);
  await scope.self.onmessage({data:{type:'init'},ports:[port]});
  return {state,read:()=>scope.detect(image,pixels)};
}

test('reconstructs body landmarks only and leaves the original pixels available',async()=>{
  const row=Array.from({length:22},()=>[.1,.2,.9,.8]).flat();
  const {state,read}=await worker([row]);
  const [pose]=await read();
  assert.equal(pose.length,33);
  assert.ok(pose.slice(0,11).every(p=>p===null));
  assert.equal(pose[11].x,.1);
  assert.equal(pose[32].presence,.8);
  assert.equal(state.loaded,0);
});

test('an empty frame remains empty, without switching models to find someone',async()=>{
  const {state,read}=await worker([]);
  assert.equal((await read()).length,0);
  assert.equal(state.fallback,0);
});

test('malformed or stalled native replies retry the same image locally and abandon the port',async()=>{
  for (const response of [null,undefined,[[1,2,3]],[Array(88).fill(NaN)],Array(6).fill(Array(88).fill(.4))]) {
    const {state,read}=await worker(response);
    assert.deepEqual(await read(),['local']);
    assert.deepEqual(await read(),['local']);
    assert.deepEqual(state,{native:1,fallback:2,loaded:1,released:1});
  }
});

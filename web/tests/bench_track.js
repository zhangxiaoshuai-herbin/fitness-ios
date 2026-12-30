'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
require('../dist/bench-track.js');
const w=320,h=200;
function picture(d=0,other=false,shift=0,plain=false){
  const g=new Uint8Array(w*h).fill(155);
  function stripe(x,y,len){
    for(let i=0;i<4;i++)g.fill(30,(y+i+shift)*w+x,(y+i+shift)*w+x+len);
  }
  if(!plain)for(let x=25;x<290;x+=45)stripe(x,18,25);
  stripe(65,66+d,190);
  if(other)stripe(65,108,190);
  return g;
}
function start(){
  const track=BenchTrack.create(picture(),w,h,0);
  assert.ok(track);
  return track;
}
test('a brief pause, two descents and a partial third use the same confirmed bar',()=>{
  const tracker=start();
  let n=0;
  function feed(list){
    for(const y of list)assert.deepEqual(tracker.sample(picture(y),++n/8),{ok:true});
  }
  feed([0,1,10,20,30,30,20,10,1,0,1,10,20,30,30,20,10,1,0]);
  const before=tracker.finish();
  assert.equal(before.partial,false);
  assert.deepEqual(before.marks,[1125,2250]);
  feed([9,19,29,30]);
  const tail=tracker.finish();
  assert.equal(tail.partial,true);
  assert.deepEqual(tail.marks,before.marks);
});
test('reject two bars, missing reference edges, camera motion, discontinuity and duplicate timestamps',()=>{
  assert.equal(BenchTrack.create(picture(0,true),w,h,0),undefined);
  assert.equal(BenchTrack.create(picture(0,false,0,true),w,h,0),undefined);
  for(const [image,t,pts] of [[picture(0,false,10),.25,.25],[picture(5),.6,.6],[picture(8),.25,.125]]){
    const tracker=start();
    assert.ok(tracker.sample(picture(1),.125,{pts:.125}).ok);
    assert.ok(tracker.sample(image,t,{pts}).stop);
    assert.ok(tracker.sample(picture(0),.375).stop);
    assert.equal(tracker.finish().partial,true);
  }
});
test('static and one-frame dips never complete a set',()=>{
  for(const steps of [[0,0,0,0],[1,12,1,0],[1,6,12,18,24,30]]){
    const tr=start();
    steps.forEach((d,i)=>tr.sample(picture(d),(i+1)/8));
    assert.deepEqual(tr.finish().marks,[]);
    assert.equal(tr.finish().partial,true);
  }
});

test('a single dim shaft between clear frames preserves tracking but cannot set a bottom',()=>{
  const dim=()=>{
    const g=picture(0,false,0,true);
    // Same fixed background and a short low-contrast central segment.
    g.set(picture().subarray(0,w*40));
    g.fill(155,40*w);
    for(let i=0;i<4;i++)g.fill(139,(100+i)*w+110,(100+i)*w+210);
    return g;
  };
  const tr=start();
  [1,10,20,30,null,28,18,8,1,0].forEach((d,i)=>{
    assert.ok(tr.sample(d===null?dim():picture(d),(i+1)/8).ok);
  });
  const data=tr.finish();
  assert.equal(data.partial,false);
  assert.equal(data.cycles[0].bottom,500);
  const uncertain=start();
  [1,10,20,30,null,null].forEach((d,i)=>uncertain.sample(d===null?dim():picture(d),(i+1)/8));
  assert.ok(uncertain.sample(picture(29),7/8).stop);
  assert.deepEqual(uncertain.finish().marks,[]);
});

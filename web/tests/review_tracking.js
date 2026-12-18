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

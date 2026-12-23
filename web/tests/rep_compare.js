'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const vm=require('node:vm');
const fs=require('node:fs');
const path=require('node:path');
const {at,pair,contrast,timingNote}=vm.runInNewContext(fs.readFileSync(path.join(__dirname,'../dist/rep-compare.js'),'utf8')+'\nRepCompare');

test('report comparison aligns the phase, including unequal descent and return times',()=>{
  for(const cycle of [{start:321,bottom:892,end:945},{start:3001,bottom:3275,end:6220}]){
    const points=Array.from({length:101},(_,i)=>at(cycle,i));
    assert.deepEqual([points[0],points[50],points[100]],[cycle.start,cycle.bottom,cycle.end]);
    assert.ok(points.every((v,i)=>Number.isSafeInteger(v)&&(!i||v>=points[i-1])));
    assert.equal(points[75],Math.round((cycle.bottom+cycle.end)/2));
    assert.equal(points[25],Math.round((cycle.bottom+cycle.start)/2));
  }
});

test('suggested repetitions use the same angle and duration priorities as the saved advice',()=>{
  function suggested(...samples){
    return Array.from(pair(samples.map(([angle,length])=>({angle,start:250,end:250+length}))));
  }
  assert.deepEqual(suggested([80,4500],[72,2100],[87,2000]),[1,2]);
  // One sample either way can change which side of 450 ms this falls on.
  assert.deepEqual(suggested([80,1500],[80,1950],[83,1550]),[0,2]);
  assert.deepEqual(suggested([80,1500],[80,2300],[83,1550]),[0,1]);
  assert.deepEqual(suggested([80,1500],[94,1949],[86,1650]),[0,2]);
  assert.deepEqual(suggested([78,1500],[78,1500]),[0,1]);
});

test('one timing rule covers the report pair and the two selected by hand',()=>{
  const reps=(...ms)=>ms.map(end=>({start:0,end,angle:85}));
  for(const delta of [200,375,449,450,500,699]){
    const c=reps(1500+delta,1500);
    assert.equal(contrast(c).kind,'uncertain');
    assert.doesNotMatch(timingNote(c,[0,2]),/慢了|接近/);
  }
  assert.equal(contrast(reps(1500,1699)).kind,'close');
  assert.equal(contrast(reps(1500,2200)).kind,'duration');
  assert.match(timingNote(reps(1500,2300),[2,0]),/第 1 次慢了约 0.8 秒/);
  assert.equal(contrast(reps(4000,4800)).kind,'uncertain');
  assert.equal(contrast(reps(4000,5300)).kind,'duration');
  assert.deepEqual(Array.from(pair(reps(4100,4800,4000))),[0,2]);
  assert.deepEqual(Array.from(pair(reps(4100,5500,4000))),[1,2]);
  assert.equal(contrast(reps(4000,4700)).kind,'close');
});

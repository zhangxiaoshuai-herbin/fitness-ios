'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const vm=require('node:vm');
const fs=require('node:fs');
const path=require('node:path');
const {at,pair}=vm.runInNewContext(fs.readFileSync(path.join(__dirname,'../dist/rep-compare.js'),'utf8')+'\nRepCompare');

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
  assert.deepEqual(suggested([80,1500],[80,1950],[83,1550]),[0,1]);
  assert.deepEqual(suggested([80,1500],[94,1949],[86,1650]),[0,2]);
  assert.deepEqual(suggested([78,1500],[78,1500]),[0,1]);
});

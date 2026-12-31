'use strict';

// node --test web/tests/review_outfit.js
// Only the canvas and landmark detector are simulated. Use the recording
// worker's own pixel sampling, person tracker and completed-rep counter.
const test=require('node:test');
const assert=require('node:assert/strict');
const vm=require('node:vm');
const {readFileSync}=require('node:fs');
require('../dist/training-appearance.js');
require('../dist/review-tracking.js');
require('../dist/rep-cycles.js');

const first={shirt:[168,61,39],shorts:[25,35,70]};
const replacement={shirt:first.shirt,shorts:[192,188,20]};
const changeAt=10;
const angles=[...Array(changeAt).fill(170),170,170,135,100,82,100,130,165,170];

function frame(angle,outfit){
  const width=720,height=406,data=new Uint8ClampedArray(width*height*4);
  const pose=Array(33).fill(null);
  const point=(x,y)=>({x:x/width,y:y/height,visibility:.95,presence:.99});
  // Construct the same side-view squat as rep_cycles.js, with fixed feet.
  const half=angle*Math.PI/360,r=55*Math.sin(half),foot=.82*height,hip=foot-2*r;
  for(const side of [0,1]){
    const x=width/2+(side?13:-13);
    pose[11+side]=point(x-12,hip-75);
    pose[23+side]=point(x,hip);
    pose[25+side]=point(x+55*Math.cos(half),foot-r);
    pose[27+side]=point(x,foot);
  }
  for(let y=Math.round(hip)-80;y<Math.round(hip)+42;y++){
    const pixel=[...(y<Math.round(hip)?outfit.shirt:outfit.shorts),255];
    for(let x=300;x<430;x++)data.set(pixel,4*(y*width+x));
  }
  return {pose,width,height,data};
}

async function review(after,profile=false){
  const worker={importScripts(){},self:{},OutfitMatcher,ReviewTracking,RepCycles,
    detector:{detect:image=>({landmarks:[image.pose]})},
    OffscreenCanvas:class {
      constructor(w,h){this.width=w;this.height=h;}
      getContext(){return {drawImage(image){this.image=image;},getImageData(){return this.image;}};}
    }};
  vm.runInNewContext(readFileSync(require.resolve('../dist/review-worker.js'),'utf8'),worker);
  function nextFrame(i){
    const take=frame(angles[i],i<changeAt?first:after);
    if(profile)take.pose[26].visibility=.31;
    return take;
  }
  const kind='squat',image=nextFrame(0);
  const preview=await worker.run({type:'preview',kind,image,time:0});
  assert.equal(preview.options.length,1);
  assert.equal(preview.options[0].selectable,true);
  await worker.run({type:'select',kind,index:0});
  let stoppedAt=null;
  for(let i=1;i<angles.length;i++){
    const image=nextFrame(i);
    const verdict=await worker.run({type:'sample',kind,image,time:i/8});
    if(verdict.stop){stoppedAt=i;break;}
    assert.equal(verdict.ok,true);
  }
  return {stoppedAt,report:await worker.run({type:'finish',kind})};
}

test('a different athlete in the same lane and shirt cannot contribute the only squat',async()=>{
  const sample=frame(angles[changeAt],replacement);
  const people=OutfitMatcher.people(sample,[sample.pose]);
  assert.deepEqual(people[0].shirt,first.shirt);
  assert.deepEqual(people[0].shorts,replacement.shorts);
  assert.equal(OutfitMatcher.match(first,people),null);
  const {stoppedAt,report}=await review(replacement);
  assert.equal(stoppedAt,changeAt,'unverified return marks: '+JSON.stringify(report.marks));
  assert.deepEqual(report.marks,[]);
});

test('side view rejects a substituted lower garment but tolerates a shirt covering it',async()=>{
  const {stoppedAt,report}=await review(replacement,true);
  assert.equal(stoppedAt,changeAt);
  assert.deepEqual(report.marks,[]);
  for(const look of [first,{shirt:first.shirt,shorts:first.shirt}]){
    const result=await review(look,true);
    assert.equal(result.stoppedAt,null);
    assert.deepEqual(result.report.marks,[2125]);
  }
});

test('the original athlete completes the same squat through a mild lighting shift',async()=>{
  const brighter=rgb=>rgb.map(channel=>channel+12);
  for(const outfit of [first,{shirt:brighter(first.shirt),shorts:brighter(first.shorts)}]){
    const {stoppedAt,report}=await review(outfit);
    assert.equal(stoppedAt,null);
    assert.deepEqual(report.marks,[2125]);
    assert.equal(report.partial,false);
  }
});

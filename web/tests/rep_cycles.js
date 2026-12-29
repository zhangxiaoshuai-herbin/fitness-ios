'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
require('../dist/rep-cycles.js');
const {create} = globalThis.RepCycles;

const rep = [170, 170, 135, 100, 82, 100, 130, 165, 170];
const standing = rep.map(() => 170);

// Construct the joints in pixels first. The same exercise should be invariant
// to the video aspect ratio, choice of near side and a horizontal mirror.
function pose(kind, left, right = left, width = 720, height = 406, fixed = false) {
  const points = Array(33).fill(null);
  const put = (i, x, y) => { points[i] = {x:x/width, y:y/height, visibility:0.95, presence:0.99}; };
  for (const [side, angle] of [left,right].entries()) {
    if (angle == null) continue;
    const radians = angle*Math.PI/360;
    const y = 0.82*height, r = fixed ? 55 : 55*Math.sin(radians), dx = r/Math.tan(radians);
    if (kind === 'squat') {
      const x = width*0.5 + (side ? 13 : -13);
      put(11+side, x-12, y-2*r-75); put(23+side, x, y-2*r);
      put(25+side, x+dx, y-r); put(27+side, x, y);
    } else {
      const x = 0.24*width;
      put(11+side, x, y-2*r); put(13+side, x+dx, y-r); put(15+side, x, y);
      put(23+side, 0.52*width, y-r); put(27+side, 0.88*width, y);
    }
  }
  return points;
}

function play(angles, {kind = 'squat', other = angles, start = 0, w = 720, h = 406,
                       edit = p => p, clock = i => i/8, fixed = false} = {}) {
  const track = create(kind);
  angles.forEach((angle,i) => {
    const p = pose(kind, angle, other[i], w, h, fixed);
    track.add(start + clock(i), edit(p,i), w, h);
  });
  return track.finish();
}

for (const kind of ['squat','pushup']) {
  test(kind+' records the observed return, not the next confirmation or a later rest frame', () => {
    const result = play([...rep,...standing,...rep], {kind, start:1.25});
    assert.deepEqual(result, {marks:[2125,4375], partial:false, reason:''});
    const mirrored = play(rep, {kind, w:406, h:720, other:rep.map(() => null),
      edit:points => points.map(p => p && {...p, x:1-p.x})});
    assert.deepEqual(mirrored, {marks:[875], partial:false, reason:''});
  });

  test(kind+' offers a replay cue only for a supported, unfinished final bend', () => {
    const run=angles=>{
      const track=create(kind);
      angles.forEach((a,i)=>track.add(i/8,a===null?[]:pose(kind,a),720,406));
      return track.finish(true);
    };
    const open=run([...rep,...rep.slice(0,6)]);
    assert.equal(open.pendingBottom,1625);
    assert.deepEqual(open.marks,[875]);
    assert.equal(open.cycles.length,1);
    assert.equal(open.partial,true);
    assert.match(open.reason,/未计入/);
    for(const tail of [rep, [170,170,75], [170,170,75,80,null], [null,170,170,75,80], standing]){
      assert.equal(run([...rep,...tail]).pendingBottom,undefined);
    }
  });

  test(kind+' never counts isolated outliers, incomplete returns, static bends or a cropped start', () => {
    for (const angles of [standing, [170,170,80,140,165,170], rep.slice(0,-1), rep.slice(3)]) {
      const result = play(angles, {kind});
      assert.deepEqual(result.marks, []);
      assert.equal(result.partial, true);
      assert.ok(result.reason);
    }
    assert.deepEqual(play(rep, {kind, fixed:true}).marks, []);
    const later = play([...rep, ...rep.slice(0,6)], {kind});
    assert.deepEqual(later.marks, [875]);
    assert.equal(later.partial, true);
  });

  test(kind+' refuses contradictory sides even when their totals happen to agree', () => {
    const result = play([...rep,...standing], {kind, other:[...standing,...rep]});
    assert.deepEqual(result.marks, []);
    assert.equal(result.partial, true);
    assert.match(result.reason, /左右/);
    assert.deepEqual(play(rep, {kind, other:standing}).marks, []);
  });

  test(kind+' cannot splice two sides at an occlusion', () => {
    const left = rep.map((angle,i) => i < 5 ? angle : null);
    const right = rep.map((angle,i) => i >= 5 ? angle : null);
    assert.deepEqual(play(left, {kind, other:right}).marks, []);
    const hidden = play(rep, {kind, edit:(p,i) => i===5 ? null : p});
    assert.deepEqual(hidden.marks, []);
    assert.equal(hidden.partial, true);
  });
}

test('the recording clock cannot bridge a missing frame, freeze, reversal or invalid timestamp', () => {
  for (const clock of [
    i => i/8+(i>=5 ? 0.125 : 0), i => i/8+(i>=5 ? 2 : 0),
    i => i===5 ? 0.5 : i/8, i => i===5 ? 0.25 : i/8, i => i===5 ? NaN : i/8
  ]) {
    const result = play(rep, {clock});
    assert.deepEqual(result.marks, []);
    assert.equal(result.partial, true);
  }
  const separate = play([...rep,...rep], {clock:i => i/8+(i>=9 ? 1 : 0)});
  assert.deepEqual(separate.marks, [875,3000]);
  assert.equal(separate.partial, true);
});

test('a false far knee, unsupported confidence or off-screen ankle cannot supply a return', () => {
  const degraded = play(rep, {other:standing, edit:p => {
    p[26].visibility = 0.42;
    return p;
  }});
  assert.deepEqual(degraded, {marks:[875], partial:false, reason:''});
  for (const invalid of [{x:-0.1}, {y:NaN}, {visibility:0.1}, {presence:0.1}, {visibility:undefined}]) {
    const result = play(rep, {edit:p => {
      for (const i of [27,28]) Object.assign(p[i], invalid);
      return p;
    }});
    assert.deepEqual(result.marks, []);
    assert.ok(result.partial);
  }
  const noPresence = play(rep, {edit:p => {
    for (const joint of p) if (joint) delete joint.presence;
    return p;
  }});
  assert.deepEqual(noPresence.marks, [875]);
});

test('standing arm curls and lying knee bends fail the exercise-specific posture gates', () => {
  const standingCurl = play(rep, {kind:'pushup', edit:p => {
    for (const i of [27,28]) p[i].x = 0.3;
    return p;
  }});
  const lyingBend = play(rep, {edit:p => {
    for (const i of [11,12]) p[i].y = 0.9;
    return p;
  }});
  for (const r of [standingCurl, lyingBend]) {
    assert.deepEqual(r.marks, []);
    assert.ok(r.partial);
  }
});

test('empty, degenerate and malformed observations never become 0 clean reps', () => {
  assert.throws(() => create('legpress'), RangeError);
  const t = create('squat');
  assert.equal(t.finish().partial, true);
  for (const [i,p] of [null, [], Array(33).fill({x:0.4,y:0.4,visibility:1}), pose('squat',170)].entries()) {
    t.add(i/8,p,i===3 ? NaN : 720,406);
  }
  assert.equal(t.finish().partial, true);
  assert.deepEqual(t.finish().marks, []);
});

test('two videos do not share phase and callers cannot mutate a completed report', () => {
  const a = create('squat'), b = create('squat');
  rep.forEach((angle,i) => {
    const points = pose('squat',angle);
    a.add(i/8,points,720,406);
    if (i>=4) b.add(i/8,points,720,406);
  });
  const first = a.finish();
  first.marks.push(999);
  assert.deepEqual(a.finish().marks, [875]);
  assert.deepEqual(b.finish().marks, []);
});

test('an unfinished shallow descent leaves earlier, complete returns available for review', () => {
  const result = play([...rep, 145, 127, 124, 121]);
  assert.deepEqual(result.marks, [875]);
  assert.equal(result.partial, true);
});

test('a far-side gap during rest cannot excuse a fully observed contradictory repetition', () => {
  const result = play([...standing,...rep], {other:[...standing.map(() => null),...standing]});
  assert.deepEqual(result.marks, []);
  assert.match(result.reason, /左右/);
});

// Near-side angle traces measured at 8 Hz by the browser Lite model on the
// public-domain clips cited in Tests/Fixtures/SOURCES.md. Reconstruct simple
// limb geometry from those angles; the real decoder/pose run is separate.
test('the measured near-side angle sequences keep all three observed returns', () => {
  const squat = [
    173,173,173,174,174,174,174,171,169,153,131,113,101,88,115,87,82,102,79,76,
    88,98,113,138,155,171,176,177,180,176,177,174,176,176,177,162,142,116,102,92,
    82,84,90,85,102,84,94,112,143,163,177,177,179,179,177,180,180,180,177,177,
    160,139,116,100,87,92,91,92,97,85,97,111,139,163,177,179,179,180,180,179
  ];
  const pushup = [
    171,173,173,171,171,172,172,177,170,163,153,145,133,112,99,84,77,75,75,73,
    66,65,68,89,105,132,149,167,171,176,175,175,176,178,172,173,171,172,170,162,
    156,136,128,111,96,79,70,71,67,67,68,68,71,96,116,137,157,171,175,178,173,
    177,174,173,175,178,169,154,137,119,98,78,64,64,66,64,67,65,70,67,93,105,
    135,154,163,172,172,172,174,173,174,172
  ];
  for (const [kind, angles, expected] of [
    ['squat', squat, [3250,6250,9250]], ['pushup', pushup, [3400,7120,10500]]
  ]) {
    const result = play(angles, {kind, other:angles.map(() => null)});
    assert.equal(result.partial, false);
    assert.equal(result.marks.length, 3);
    result.marks.forEach((mark,i) => assert.ok(Math.abs(mark-expected[i]) <= 250));
  }
});

test('a frame held over later grid points cannot confirm either end of a movement',()=>{
  for(const kind of ['squat','pushup']){
    function run(angles){
      const cycle=create(kind);
      angles.forEach((angle,i)=>{
        if(angle===null)assert.equal(cycle.hold(i/8),true);
        else cycle.add(i/8,pose(kind,angle),720,406);
      });
      return cycle.finish(true);
    }
    const top=run([170,170,135,100,82,100,130,165,null,null]);
    assert.deepEqual(top.marks,[]);
    assert.equal(top.partial,true);
    assert.equal(top.pendingBottom,500);
    const bottom=run([170,170,135,82,null,null,130,165,170]);
    assert.deepEqual(bottom.marks,[]);
    assert.equal(bottom.partial,true);
    const real=run([170,170,135,100,82,100,130,165,null,170]);
    assert.deepEqual(real.marks,[875]);
    assert.equal(real.partial,false);
  }
  const t=create('squat');
  assert.equal(t.hold(.125),false);
  t.add(0,pose('squat',170),720,406);
  for(const bad of [0,-1,.25,NaN,Infinity])assert.equal(t.hold(bad),false);
});

function observed(kind,alter,mirror=false){
  const track=create(kind);
  rep.forEach((a,i)=>{
    const p=pose(kind,a);
    alter(p,i);
    if(mirror)for(const point of p)if(point)point.x=1-point.x;
    track.add(i/8,p,720,406);
  });
  return track.finish(true);
}
test('push-up cue requires a persistent, clear bilateral shoulder-ankle offset',()=>{
  for(const sign of [-1,1]){
    const shift=(p,i)=>{if(i>=3&&i<=5)for(const k of [23,24])p[k].y+=sign*.105;};
    for(const mirror of [false,true]){
      const r=observed('pushup',shift,mirror);
      assert.equal(r.partial,false);
      assert.equal(r.cycles[0].issue,sign>0?'hipsLow':'hipsHigh');
      assert.equal(r.cycles[0].at,500);
      assert.equal(JSON.stringify(r).includes('shoulder'),false);
    }
    for(const change of [
      (p,i)=>{if(i===4)shift(p,i);},
      (p,i)=>{shift(p,i);p[24].visibility=.74;},
      (p,i)=>{shift(p,i);p[24].x+=.15;},
      (p,i)=>{shift(p,i);if(i===4)p[24].y-=sign*.105;}
    ]) assert.equal(observed('pushup',change).cycles[0].issue,undefined);
  }
});
test('squat cue compares shoulder rise to hip rise only on the ascent',()=>{
  const lean=(p,i)=>{
    if(i===5||i===6)for(const k of [11,12]){
      p[k].y+=17/406;p[k].x-=36/720;
    }
  };
  // Extend the upward phase so that we observe two different rising frames.
  const squat=(edit)=>{
    const track=create('squat');
    [170,170,135,100,82,112,125,165,170].forEach((a,i)=>{
      const p=pose('squat',a);edit(p,i);track.add(i/8,p,720,406);
    });
    return track.finish(true);
  };
  const c=squat(lean).cycles[0];
  assert.equal(c.issue,'hipsFirst');
  assert.equal(c.at,750);
  for(const edit of [()=>{},(p,i)=>lean(p,i+3),(p,i)=>{lean(p,i);p[12].visibility=.68;}])
    assert.equal(squat(edit).cycles[0].issue,undefined);
});

test('live coach waits for return and resets on subject loss, delayed frames or new set',()=>{
  const run=(scenario,sign=1)=>{
    const coach=RepCycles.live(),events=[];
    rep.forEach((angle,i)=>{
      const points=pose('pushup',angle);
      if(i>=3 && i<=5)for(const k of [23,24])points[k].y+=.105*sign;
      const token=scenario==='new'&&i>=5?2:1;
      const sample=coach.observe(scenario==='lost' && i===5?null:{kind:'pushup',token},
        i/8+(scenario==='delay' && i>=5?.24:0),points,720,406);
      if(sample)events.push([i,sample]);
    });
    return events;
  };
  for(const scenario of ['lost','new','delay'])assert.deepEqual(run(scenario),[]);
  for(const sign of [1,-1]){
    const events=run('solo',sign);
    assert.deepEqual(events,[[8,{token:1,complete:true,issue:sign>0?'hipsLow':'hipsHigh'}]]);
  }
});

test('squat cue follows a full return, not the first sign of a hip rise',()=>{
  const coach=RepCycles.live(), events=[];
  [170,170,135,100,82,112,125,165,170].forEach((a,i)=>{
    const p=pose('squat',a);
    if(i===5||i===6)for(const k of [11,12]){p[k].y+=17/406;p[k].x-=36/720;}
    const result=coach.observe({token:6,kind:'squat'},i/8,p,720,406);
    assert.equal(coach.returning(),i===6 || i===7);
    if(result)events.push([i,result]);
  });
  assert.deepEqual(events,[[8,{token:6,complete:true,issue:'hipsFirst'}]]);
});

for(const kind of ['squat','pushup']){
  function liveReturns(angles,interrupt){
    const coach=RepCycles.live(),events=[];
    angles.forEach((angle,i)=>{
      const change=i>=rep.length;
      const token=change && interrupt==='set'?5:4;
      const time=i/8+(change && interrupt==='gap'?.24:0);
      const result=coach.observe({kind,token},time,
        change && interrupt==='loss' && i===rep.length?null:pose(kind,angle),720,406);
      if(result)events.push([i,result.token,result.issue]);
    });
    return events;
  }
  test(kind+' uses a confirmed extension to start the next uninterrupted repetition',()=>{
    const backToBack=[...rep,...rep.slice(2),...rep.slice(2)];
    assert.deepEqual(liveReturns(backToBack),[[8,4,null],[15,4,null],[22,4,null]]);
    for(const interruption of ['loss','set','gap']){
      assert.deepEqual(liveReturns(backToBack.slice(0,16),interruption),[[8,4,null]]);
    }
    assert.deepEqual(liveReturns([...rep,...standing,...standing]),[[8,4,null]]);
    assert.deepEqual(liveReturns(rep.slice(2)),[]);
  });
  test(kind+' does not truncate a full rep across the old twelve-second timeout',()=>{
    for(const frames of [92,93,94,95,96,97,188,189,190,191,192]){
      const sequence=[...Array(frames).fill(170),...rep];
      assert.deepEqual(liveReturns(sequence),[[frames+8,4,null]],String(frames));
    }
  });
}

// A seated lifter can be framed from the waist up. Both upper landmarks
// must visibly travel down and return on the same side.
function seated(frames,side=0){
  const track=create('pulldown');
  frames.forEach((step,i)=>{
    const pose=Array(33).fill(null);
    const point=(x,y,visibility=1)=>({x:side?1-x:x,y,visibility});
    pose[11+side]=point(.4,.5);
    pose[23+side]=point(.38,.86);
    const bent=step==='low' || step==='weak';
    pose[13+side]=bent?point(.55,.55):point(.43,.3);
    pose[15+side]=bent?point(.59,.35,step==='weak' ? .5 : 1):point(.46,.1,step==='blur' ? .5 : 1);
    if(step==='short'){
      pose[13+side]=point(.42,.46);
      pose[15+side]=point(.42,.41);
    }
    track.add(i/8,step==='gap'?null:pose,400,400);
  });
  return track.finish(true);
}

test('pulldown needs a visible dip, same arm and a confirmed overhead return',()=>{
  for(const side of [0,1]){
    const r=seated(['up','up','low','low','low','up','up'],side);
    assert.deepEqual(r.marks,[625]);
    assert.equal(r.partial,false);
    assert.equal(r.cycles[0].issue,undefined);
  }
  const isolated=seated(['up','up','short','low','low','low','up','up']);
  assert.deepEqual(isolated.marks,[750]);
  assert.equal(isolated.partial,false);
  for(const mid of [['short','short','low','low'],['low','short','low'],['short','short'],['weak','weak'],['low','weak'],['low','weak','low'],['low','gap','low'],['blur','blur','blur','low','low']]){
    assert.deepEqual(seated(['up','up',...mid,'up','up']).marks,[]);
  }
  for(const end of [['up'],['blur','up'],['up','blur'],['up','short']]){
    const r=seated(['up','up','low','low',...end]);
    assert.deepEqual(r.marks,[]);
    assert.match(r.reason,end.includes('short')?/缺失/:/上放回位/);
  }
});

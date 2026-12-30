'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {runInNewContext}=require('node:vm');
const read=name=>readFileSync(require.resolve('../dist/'+name+'.js'),'utf8');
const coach=runInNewContext(read('rep-compare')+'\n'+read('clip-count')+';ClipCount');
test('only replay advice for the same complete set, time window and return marks',()=>{
  const name='徒手深蹲',range=[500,4000];
  const review={movement:name,range,cycles:[{start:700,bottom:2200,end:3500,angle:95}]};
  const entry={name,amount:'1',motionReview:review,returnMarksMs:[20,3500,4500],reviewRangeMs:range};
  assert.equal(coach.savedReview({...entry,kg:12.5}),review);
  assert.equal(coach.savedReview(null),undefined);
  for(const change of [{name:'杠铃背蹲'},{amount:2},{returnMarksMs:[3400]},{reviewRangeMs:null},
    {reviewRangeMs:[500,4200]},{motionReview:{...review,partial:true}},
    {motionReview:{...review,stopReason:'lost'}}]){
    assert.equal(coach.savedReview({...entry,...change}),undefined);
  }
});
const moment=(number,name,issue)=>({number,name,info:{issue}});
test('highlight the first and last clip, prefer the latest issue for each movement',()=>{
  const a=moment(1,'杠铃背蹲','hipsFirst'),b=moment(3,'杠铃背蹲','hipsFirst');
  const other=moment(4,'徒手深蹲','hipsFirst');
  assert.equal(coach.focusFor([other,a,b]).first,a);
  assert.equal(coach.focusFor([other,b,a]).last,b);
  assert.equal(coach.focusFor([other,b,a]).count,2);
  assert.equal(coach.focusFor([a,other]).last,other);
  const push=moment(5,'俯卧撑','hipsLow');
  const changed=coach.focusFor([push,moment(2,'俯卧撑','hipsHigh'),moment(3,'俯卧撑','hipsHigh')]);
  assert.equal(changed.last,push);
  assert.equal(changed.first,null);
  assert.equal(changed.count,1);
  assert.equal(coach.focusFor([moment(6,'俯卧撑',undefined)]),undefined);
});
const rep={start:0,bottom:500,end:950,angle:85};
test('only trusted linked results with matching counts can surface a cue',()=>{
  const name='徒手深蹲', r={movement:name,cycles:[rep],range:null};
  assert.ok(coach.valid(r,name,[950],1,null));
  for(const patch of [{partial:true},{stopReason:'lost'},{movement:'俯卧撑'}])
    assert.ok(!coach.valid({...r,...patch},name,[950],1,null));
  assert.ok(!coach.valid(r,name,[940],1,null));
  assert.ok(!coach.valid(r,name,[950],2,null));
  assert.ok(!coach.valid({...r,range:[0]},name,[950],1,[0]));
});
const second={start:1100,bottom:1550,end:2050,angle:86};
const cue=(movement,change)=>coach.feedback({movement,cycles:[rep,{...second,...change}]});
test('the reported repetition and jump target match the observed issue',()=>{
  for(const [name,issue,label,tip] of [
    ['徒手深蹲','hipsFirst','肩膀没跟上','胸口'],
    ['杠铃背蹲','hipsFirst','肩膀没跟上','肩上的杠'],
    ['俯卧撑','hipsHigh','抬得','放低'],
    ['俯卧撑','hipsLow','低于','收紧']
  ]){
    const r=cue(name,{issue,at:1720,angle:104});
    assert.ok(r.what.includes('第 2 次') && r.what.includes(label) && r.tip.includes(tip));
    assert.equal(r.at,1720);
  }
});
test('ignore impossible timestamps and cross-movement flags, keep older reviews usable',()=>{
  for(const change of [{issue:'hipsFirst',at:1450},{issue:'hipsFirst',at:8000},{issue:'hipsHigh',at:1730},{}])
    assert.match(cue('徒手深蹲',change).what,/接近/);
  assert.match(cue('俯卧撑',{angle:103}).what,/屈肘少.*18°/);
  assert.match(cue('杠铃背蹲',{end:2870}).what,/慢了/);
  assert.ok(coach.supports('高位下拉'));
  assert.match(cue('高位下拉',{angle:103}).what,/屈肘少.*18°/);
  assert.match(cue('高位下拉',{issue:'hipsFirst',at:1730}).what,/接近/);
  assert.ok(coach.supports('杠铃卧推'));
  for(const name of ['传统硬拉','杠铃俯身划船','坐姿哑铃推举']){
    assert.ok(coach.check(name));assert.equal(coach.supports(name),false);
  }
});

test('a sampling shift must not turn an uncertain duration into a correction',()=>{
  const make=(start,end)=>({start,end,bottom:start+500,angle:80});
  for(const end of [4566,4691]){
    const cycles=[make(2566,end),make(5941,7691),make(9066,10691)];
    const before=structuredClone(cycles);
    const r=coach.feedback({movement:'徒手深蹲',cycles});
    assert.match(r.what,/平均每隔约 3(\.1)? 秒回位一次，含中间休息/);
    assert.doesNotMatch(r.what,/慢了|接近/);
    assert.equal(r.at,cycles[2].bottom);
    assert.equal(r.issue,undefined);
    assert.deepEqual(cycles,before);
  }
  const c=[make(0,1500),make(4500,6500)];
  assert.match(coach.feedback({movement:'俯卧撑',cycles:c}).what,/两次回位相隔约 5 秒/);
  c[1].end=7200;
  assert.match(coach.feedback({movement:'俯卧撑',cycles:c}).what,/第 2 次比第 1 次慢了约 1.2 秒/);
  c[1].angle=100;
  assert.match(coach.feedback({movement:'俯卧撑',cycles:c}).what,/屈肘少/);
});

test('bench reminders compare the push only and reject unrelated pose fields',()=>{
  const movement='杠铃卧推';
  const a={source:'bar',start:125,bottom:750,end:1250};
  const b={source:'bar',start:2000,bottom:2625,end:4125};
  const review={movement,range:null,cycles:[a,b]};
  const valid=r=>coach.valid({...review,cycles:[a,r]},movement,[1250,4125],2,null);
  assert.equal(valid(b),true);
  const cue=coach.feedback(review);
  assert.equal(cue.at,2625);
  assert.match(cue.what,/第 2 次推起比第 1 次慢约 1.0 秒/);
  assert.equal(cue.issue,undefined);
  for(const bad of [{angle:80},{issue:'hipsFirst'},{source:null},{bottom:4000},{start:1000}])
    assert.equal(valid({...b,...bad}),false);
});

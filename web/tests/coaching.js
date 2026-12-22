'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {runInNewContext}=require('node:vm');
const coach=runInNewContext(readFileSync(require.resolve('../dist/clip-count.js'),'utf8')+';ClipCount');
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
  for(const name of ['杠铃卧推','传统硬拉','杠铃俯身划船','高位下拉','坐姿哑铃推举']){
    assert.ok(coach.check(name));assert.equal(coach.supports(name),false);
  }
});

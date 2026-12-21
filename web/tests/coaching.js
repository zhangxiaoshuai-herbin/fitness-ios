'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const {readFileSync}=require('node:fs');
const {runInNewContext}=require('node:vm');
const coach=runInNewContext(readFileSync(require.resolve('../dist/clip-count.js'),'utf8')+';ClipCount');
const rep={start:0,bottom:500,end:950,angle:85};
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

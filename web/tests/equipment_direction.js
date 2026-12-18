'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const fs=require('node:fs'),vm=require('node:vm'),path=require('node:path');
const env={};env.window=env;
for(const file of ['equipment','alignment']){
  vm.runInNewContext(fs.readFileSync(path.join(__dirname,'../dist/'+file+'.js'),'utf8'),env);
}
const {correction}=env.FitnessAlignment;
for(const {id,anchors} of env.FitnessEquipment.templates){
  test(id+' gives specific guidance only for coherent offsets',()=>{
    const shift=(x,y,s=1)=>anchors.map(p=>({x:.5+(p.x-.5)*s+x,y:.5+(p.y-.5)*s+y}));
    assert.equal(correction(anchors,anchors),'');
    assert.match(correction(anchors,shift(.06,0)),/向右/);
    assert.match(correction(anchors,shift(-.06,0)),/向左/);
    assert.match(correction(anchors,shift(0,.06)),/降低/);
    assert.match(correction(anchors,shift(0,-.06)),/升高/);
    assert.match(correction(anchors,shift(0,0,.86)),/往前/);
    assert.match(correction(anchors,shift(0,0,1.12)),/往后/);
    assert.equal(correction(anchors,[...anchors].reverse()),'');
    const taps=shift(0,0);taps[0].x+=.12;
    assert.equal(correction(anchors,taps),'');
    const gate=env.FitnessAlignment.create();
    const video={readyState:3,videoWidth:720,videoHeight:540,srcObject:{}};
    const verdict=gate.sample(video,anchors,shift(.06,0),0);
    assert.equal(verdict.code,'position');
    assert.equal(verdict.ready,false);
    assert.ok(verdict.message.includes('向右'));
  });
}
env.document={createElement:()=>({getContext:()=>({})})};

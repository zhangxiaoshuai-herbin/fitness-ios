'use strict';
const test=require('node:test');
const assert=require('node:assert/strict');
const vm=require('node:vm');
const fs=require('node:fs');
const path=require('node:path');

function setup(web=false){
  const mode={value:'off'}, note={}, photo={dataset:{matched:'yes'}}, stop={hidden:true};
  const root={isConnected:true,querySelector:()=>note};
  const nodes={'#coach-control':root,'#coach-mode':mode,'#training-photo':photo,'#camera-stop':stop};
  const document={querySelector:id=>nodes[id]};
  const out=[];
  let now=0,receive;
  const window=web?{}:{trainingHeadset:{listen:fn=>{receive=fn;},send:id=>out.push(id)}};
  const box=vm.createContext({document,window,performance:{now:()=>now}});
  for(const file of ['clip-count','coach-voice'])
    vm.runInContext(fs.readFileSync(path.join(__dirname,'../dist/'+file+'.js'),'utf8'),box);
  const app=box.CoachVoice;
  function open(option='live',owner='a',name='徒手深蹲'){
    app.mount(name,owner,[]);
    assert.equal(mode.value,'off');
    if(root.hidden)return;
    mode.value=option;mode.onchange();
    if(receive)receive('ready');
    app.start({},owner,name);
  }
  const rep=(issue='hipsFirst',token=app.query()?.token)=>{
    now+=5000; app.feedback({token,complete:true,issue},true);
  };
  return {out,app,open,rep,mode,root,photo,note,stop,receive:s=>receive(s)};
}

test('one cue per issue, only the same owner and movement get a reminder',()=>{
  const {open,rep,out,app}=setup();
  open();const token=app.query().token;
  rep('hipsLow');rep();rep();
  assert.deepEqual(out,['on','preview','squat','hipsFirst']);
  app.end(false);open();
  assert.equal(out.at(-1),'last_hipsFirst');
  rep('hipsFirst',token);
  assert.equal(out.at(-1),'last_hipsFirst');
  rep();app.end(false);open('live','b');
  assert.equal(out.at(-1),'squat');
  rep();app.end(false);open('live','b','俯卧撑');
  assert.equal(out.at(-1),'push');
});

test('rest only, interruption, loss and disconnect do not queue stale cues',()=>{
  const {open,rep,out,app,receive,mode}=setup();
  open('rest');rep();
  assert.deepEqual(out,['on','preview']);
  app.end(false);
  assert.equal(out.at(-1),'hipsFirst');
  open('rest');rep();app.end(true);
  assert.equal(out.at(-1),'quiet');
  open();rep();app.feedback(null,false);app.end(false);
  assert.equal(out.at(-1),'quiet');
  open();receive('stopped');rep();
  assert.equal(out.at(-1),'off');
  assert.equal(mode.value,'off');assert.equal(app.query(),null);
});

test('web text, unsupported exercise, missing lock and no headset',()=>{
  const web=setup(true);web.open();
  assert.match(web.note.textContent,/脚掌/);web.rep();
  assert.match(web.note.textContent,/臀部先抬/);
  assert.deepEqual(web.out,[]);
  const t=setup();t.open('live','a','卧推');assert.ok(t.root.hidden);
  t.photo.dataset.matched='no';t.open();
  assert.match(t.note.textContent,/未锁定/);
  assert.deepEqual(t.out,['on','preview']);
  t.receive('headset');assert.equal(t.mode.value,'off');
  assert.match(t.note.textContent,/请先连接耳机/);
});

test('a confirmed recovery clears the pause text without repeating the last spoken cue',()=>{
  for(const option of ['rest','live']){
    const {app,note,out,open,rep}=setup();
    open(option);
    rep();
    app.feedback(null,false);
    assert.match(note.textContent,/已暂停/);
    const sent=out.slice();
    app.feedback(null,true);
    assert.match(note.textContent,option==='rest'?/重新跟随，组间提醒/:/动作提醒已恢复/);
    app.end(false);
    assert.deepEqual(out,sent);
  }
});

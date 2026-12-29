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
  for(const file of ['rep-compare','clip-count','coach-voice'])
    vm.runInContext(fs.readFileSync(path.join(__dirname,'../dist/'+file+'.js'),'utf8'),box);
  const app=box.CoachVoice, originalLock=Symbol();
  function open(option='live',owner='a',name='徒手深蹲',context={lock:originalLock}){
    app.mount(name,owner,[]);
    assert.equal(mode.value,'off');
    if(root.hidden)return;
    mode.value=option;mode.onchange();
    if(receive)receive('ready');
    app.start({},owner,name,context);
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

test('a saved whole-set review supersedes unreliable live cues and never restores a corrected issue',()=>{
  const {app,open,out,rep}=setup();
  const lock=Symbol(), name='俯卧撑';
  const review={movement:name,range:null,cycles:[
    {start:500,bottom:920,end:1500,angle:83,at:1200,issue:'hipsLow'}
  ]};
  const entry={name,videoClipID:'one',sets:'1',amount:'1',returnMarksMs:[1500],motionReview:review};
  const next=context=>open('live','a',name,{lock,...context});
  next();rep('hipsHigh');app.feedback(null,false);app.end(false);
  next({reviewed:true,entry});
  assert.equal(out.at(-1),'last_hipsLow');
  for(const edited of [null,{...entry,amount:'4'},{...entry,motionReview:null},
        {...entry,motionReview:{...review,partial:true}},
        {...entry,motionReview:{...review,range:[0,1800]},reviewRangeMs:[0,1800]},
        {...entry,motionReview:{...review,cycles:[{...review.cycles[0],issue:null}]}}]){
    rep('hipsHigh');app.end(false);
    next({reviewed:true,entry:edited});
    assert.equal(out.at(-1),'push');
  }
});

test('a fresh training photo cannot inherit the earlier live correction',()=>{
  const {app,open,out,rep}=setup();
  const next=lock=>open('live','same workout','徒手深蹲',{lock});
  const first=Symbol();
  next(first);rep();app.end(false);
  next(first);assert.equal(out.at(-1),'last_hipsFirst');
  rep();app.end(false);
  next(Symbol());assert.equal(out.at(-1),'squat');
  next(null);rep();app.end(false);
  next(null);assert.equal(out.at(-1),'squat');
});

test('only the latest complete live rep can queue a correction for rest or the next set',()=>{
  for(const mode of ['live','rest']){
    const {app,open,out,rep,note}=setup();
    open(mode);
    const token=app.query().token;
    // Still inside the opening cooldown. Both modes would otherwise save this cue.
    app.feedback({token,complete:true,issue:'hipsFirst'},true);
    rep(null);
    app.end(false);
    assert.ok(!out.includes('hipsFirst'));
    assert.match(note.textContent,/完整分析/);
    open();assert.equal(out.at(-1),'squat');
  }
});

test('a clean return clears the displayed issue and a pending opposite cue is replaced',()=>{
  const web=setup(true);
  web.open();web.rep();web.rep(null);
  assert.doesNotMatch(web.note.textContent,/臀部先抬/);
  const {open,rep,app,out}=setup();
  open('rest','a','俯卧撑');
  rep('hipsHigh');rep('hipsLow');
  const token=app.query().token;
  app.feedback({token,complete:false,issue:null},true);
  app.feedback({token:token-1,complete:true,issue:null},true);
  app.end(false);
  assert.equal(out.at(-1),'hipsLow');
  assert.ok(!out.includes('hipsHigh'));
});

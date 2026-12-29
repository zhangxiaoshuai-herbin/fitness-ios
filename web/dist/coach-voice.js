'use strict';

// Playback is an explicit choice for this camera screen. Only fixed cue
// identifiers go to the Android host, never speech text from a user or a photo.
globalThis.CoachVoice=(()=>{
  const names=new Map([['徒手深蹲','squat'],['杠铃背蹲','bar'],['俯卧撑','push']]);
  const issues=['hipsFirst','hipsLow','hipsHigh'];
  const lines={
    preview:'耳机已连接，准备好再开始。',squat:'脚掌踩稳，胸口和臀部一起起。',
    bar:'稳住上身，肩上的杠和臀部一起起。',push:'收紧腹部，胸口和髋部一起动。',
    hipsFirst:'刚才臀部先抬了。下一次，胸口一起起。',
    hipsLow:'刚才髋部低了。收紧腹部，胸髋一起起。',
    hipsHigh:'刚才臀部抬高了。肩、髋、脚踝排成一线。',
    last_hipsFirst:'上次臀部先抬了。这组让肩和臀一起起。',
    last_hipsLow:'上次髋部下沉了。这组收紧腹部，胸髋一起起。',
    last_hipsHigh:'上次臀部偏高。这组留意肩、髋和脚踝成一线。'
  };
  let ui,previous,serial=0;
  function reminder(name,logs){
    for(const log of logs||[]){
      if(!Array.isArray(log?.entries))continue;
      const e=log.entries.slice().reverse().find(row=>row?.name===name);
      if(!e)continue;
      const r=ClipCount.savedReview(e);
      if(!r || !e.videoClipID)return;
      const f=ClipCount.feedback(r), c=r.cycles[f.i];
      return c?.at===f.at && issues.includes(c.issue) && f.at!==c.bottom ? c.issue : undefined;
    }
  }
  function close(){
    ui?.close();ui=null;
  }
  function mount(name,owner,logs){
    close();
    const root=document.querySelector('#coach-control'), mode=document.querySelector('#coach-mode');
    if(!root || !mode)return;
    root.hidden=true;
    if(!owner || !names.has(name))return;
    if(previous?.owner!==owner)previous=null;
    root.hidden=false;
    const note=root.querySelector('small'), native=window.trainingHeadset;
    let active=false,recording=false,speaking=false,token,issue,lock,observed=false,lastCue=-Infinity,announced,paused=false;
    const sayText=text=>{
      if(note.textContent!==text)note.textContent=text;
      note.hidden=text===base();
    };
    const base=()=>native?'连接耳机后开启试听。拍照锁定后可获得动作提醒。':'拍照锁定后显示动作提醒。耳机播报仅限安卓试用版。';
    function halt(){
      if(speaking)native?.send('quiet');
      speaking=false;
    }
    function off(text){
      if(active)native?.send('off');
      active=recording=speaking=false;token=issue=null;
      mode.value='off';sayText(text||base());
    }
    function say(id){
      if(!active || !root.isConnected || document.hidden || !Object.hasOwn(lines,id))return;
      sayText(lines[id]);
      if(native){native.send(id);speaking=true;}
      lastCue=performance.now();
    }
    if(native)native.listen(state=>{
      if(!active || !root.isConnected)return;
      if(state==='ready'){say('preview');return;}
      if(state==='playing')return;
      if(state==='done'){speaking=false;return;}
      if(state==='headset')off('请先连接耳机，再开启语音。');
      if(state==='stopped')off('语音已关闭。需要时请重新开启。');
      if(state==='language')off('未找到可用的离线中文语音，请检查系统语音设置。');
      if(state==='error')off('语音暂时不可用，录像仍可继续。');
    });
    mode.onchange=()=>{
      if(mode.value==='off'){off();return;}
      if(document.querySelector('#camera-stop')?.hidden===false && !active){off('请在开录前选择提醒方式。');return;}
      if(!active){
        active=true;
        if(native){sayText('正在检查耳机和本机中文语音…');native.send('on');}
        else sayText('将显示文字提醒，请先拍照锁定本人。');
      }else if(mode.value==='rest')halt();
    };
    sayText(base());
    ui={
      start(recorder,who,movement,context={}){
        const last=previous;
        previous=null;
        if(!active || owner!==who || movement!==name)return;
        lock=context.lock;
        recording=true;token=++serial;issue=null;observed=false;announced=null;paused=false;
        // The adopted movie wins, including a corrected count or no issue.
        // Never fall through to an older cue when that review is invalid.
        let prior;
        if(context.reviewed){
          if(lock!=null && context.entry && context.entry.reviewRangeMs==null)
            prior=reminder(name,[{entries:[context.entry]}]);
        }else if(last?.owner===owner && last.name===name){
          if(lock!=null && last.lock===lock)prior=last.issue;
        }else prior=reminder(name,logs);
        if(document.querySelector('#training-photo')?.dataset.matched==='yes'){
          if(mode.value==='live')say(prior?'last_'+prior:names.get(name));
          else sayText('组间提醒已开，练完这组再看反馈。');
        }else {paused=true;sayText('本组未锁定本人，先正常录像。');}
      },
      query(){
        return active && recording && !document.hidden ? {token,kind:name==='俯卧撑'?'pushup':'squat'} : null;
      },
      feedback(event,locked){
        if(!active || !recording)return;
        if(!locked){
          halt();issue=null;observed=false;paused=true;
          sayText('看不清本人，已暂停动作提醒。');return;
        }
        if(paused){
          paused=false;
          sayText(mode.value==='rest'?'已重新跟随，组间提醒已开。':'已重新跟随，动作提醒已恢复。');
        }
        if(!event || event.token!==token || !event.complete)return;
        observed=true;
        // Only a completed return for this recording may retire a live
        // correction. A quiet frame alone tells us nothing about the rep.
        if(event.issue==null){
          if(issue){
            if(announced===issue)halt();
            issue=null;announced=null;
            sayText(mode.value==='rest'?'组间提醒已开，练完这组再看反馈。':'正在跟随，继续按自己的节奏练。');
          }
          return;
        }
        if(!issues.includes(event.issue) || (name==='俯卧撑')===(event.issue==='hipsFirst'))return;
        issue=event.issue;
        if(mode.value==='live' && announced!==issue && performance.now()-lastCue>=4000){
          say(issue);announced=issue;
        }
      },
      end(interrupted){
        if(!recording)return;
        recording=false;token=null;
        if(interrupted || !observed){halt();previous=null;return;}
        previous={name,owner,issue,lock};
        if(issue && announced!==issue)say(issue);
        else if(!issue)sayText('这组已结束，完整分析请看训练报告。');
      },
      close(){off();root.hidden=true;mode.onchange=null;native?.listen(null);}
    };
  }
  return {mount,close,reminder,start:(...args)=>ui?.start(...args),end:bad=>ui?.end(bad),
    query:()=>ui?.query(),feedback:(...args)=>ui?.feedback(...args)};
})();

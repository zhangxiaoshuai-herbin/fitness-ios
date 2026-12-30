'use strict';

// Every run is tied to a single dialog, range, user choice and video.
// Pose data stays in a disposable Worker. Only explicit adoption adds marks.
const ClipCount=(()=>{
  const kinds=new Map([['徒手深蹲','squat'],['杠铃背蹲','squat'],['俯卧撑','pushup'],['高位下拉','pulldown'],['杠铃卧推','bench']]);
  const supports=name=>kinds.has(name);
  const replayFor=new WeakMap(), starters=new WeakMap();
  function startReview(button,verified){
    starters.get(button)?.(verified===true);
  }
  const element=(tag,name,text)=>{
    const node=document.createElement(tag);
    if(name)node.className=name;
    if(text)node.textContent=text;
    return node;
  };
  function button(id,text,fn){
    const b=element('button','',text);b.type='button';if(id)b.id=id;b.onclick=fn;return b;
  }
  function valid(review,name,times,amount,bounds){
    const c=review?.cycles;
    return supports(name) && review?.movement===name && !review.partial && !review.stopReason &&
      Array.isArray(c) && c.length>0 && Array.isArray(times) &&
      (!bounds || (Array.isArray(bounds) && bounds.length===2 && bounds.every(Number.isSafeInteger) &&
        bounds[0]>=0 && bounds[0]<bounds[1])) &&
      c.length===amount && c.length===times.length && JSON.stringify(review.range)===JSON.stringify(bounds) &&
      c.every((r,i)=>r && [r.start,r.bottom,r.end].every(Number.isSafeInteger) &&
        r.start>=0 && r.start<r.bottom && r.bottom<r.end &&
        (name==='杠铃卧推'?r.source==='bar' && r.angle===undefined && r.end-r.start>=500 &&
          r.bottom-r.start>=200 && r.end-r.bottom>=200 && !r.issue :
          Number.isSafeInteger(r.angle) && r.angle>0 && r.angle<=115) &&
        r.end===times[i] && (!i || r.start>=c[i-1].end) &&
        (!bounds || (r.start>=bounds[0] && r.end<=bounds[1])));
  }
  const checks=new Map([
    ['徒手深蹲','脚掌踩稳，起身时让胸口和臀部一起往上走。'],
    ['杠铃背蹲','稳住躯干，脚踩住地面，让肩上的杠和臀部一起升起。'],
    ['俯卧撑','收紧腹部和臀部，胸口和髋部一起下、一起起。'],
    ['杠铃卧推','推起时看看臀部有没有离凳。双脚踩稳，让臀部一直贴凳。'],
    ['传统硬拉','从侧面看杠有没有绕开小腿。起拉前让杠在脚中部上方，沿着腿拉起。'],
    ['杠铃俯身划船','看看拉到最后有没有突然抬胸借力。稳住上身，把杠拉向腹部。'],
    ['高位下拉','留意有没有大幅后仰。坐稳后让肩膀远离耳朵，把杆拉向上胸。'],
    ['坐姿哑铃推举','看看推到头顶时腰有没有明显拱起。双脚踩稳，收紧腹部再推。']
  ]);
  function feedback(review){
    const c=review.cycles,name=review.movement,push=name==='俯卧撑',pull=name==='高位下拉';
    const cue=checks.get(name);
    if(name==='杠铃卧推'){
      const pushTime=c.map(r=>r.end-r.bottom),slow=Math.max(...pushTime),fast=Math.min(...pushTime);
      const gap=slow-fast,changed=gap>=Math.max(625,.35*fast);
      const i=changed?pushTime.indexOf(slow):c.length-1;
      const what=changed?'第 '+(i+1)+' 次推起比第 '+(pushTime.indexOf(fast)+1)+' 次慢约 '+(gap/1000).toFixed(1)+' 秒。回看最低点有没有停顿。':
        '第 '+(i+1)+' 次杠铃下放约 '+((c[i].bottom-c[i].start)/1000).toFixed(1)+' 秒，推起约 '+(pushTime[i]/1000).toFixed(1)+' 秒。';
      return {i,at:c[i].bottom,what,tip:'自己检查臀部有没有离凳，双脚有没有踩稳。'};
    }
    for(const [i,r] of c.entries()){
      if(!Number.isSafeInteger(r.at)||r.at<=r.start||r.at>=r.end)continue;
      const rep='第 '+(i+1)+' 次';
      if(push && (r.issue==='hipsLow'||r.issue==='hipsHigh')){
        const low=r.issue==='hipsLow';
        const finding=low?'髋部低于肩和脚踝的连线。':'臀部抬得比肩踝连线高。';
        return {i,at:r.at,issue:r.issue,finding,what:rep+'，'+finding,
          tip:low?'先收紧腹部和臀部，再把地面推开，让髋跟着胸口一起升起。':'臀部稍微放低，肩、髋和脚踝排成一条线，再一起下放。'};
      }
      if(!push && !pull && r.issue==='hipsFirst' && r.at>r.bottom){
        const finding='起身时，臀部先抬了，肩膀没跟上。';
        return {i,at:r.at,issue:r.issue,finding,what:rep+finding,tip:cue};
      }
    }
    const {kind,i,j,gap}=RepCompare.contrast(c);
    if(kind==='angle'){
      return {i,at:c[i].bottom,what:'第 '+(i+1)+' 次比第 '+(j+1)+' 次'+(push||pull?'屈肘':'屈膝')+'少，画面里相差约 '+gap+'°。',
        tip:pull?'对比两次下拉时肘部停在哪里，看看后一次有没有提前上放。':push?'保持身体成一条线，每次让胸口下放到相近的高度。':'脚掌踩稳，在能控制的范围里，每次蹲到相近的高度。'};
    }
    if(kind==='duration'){
      return {i,at:c[i].bottom,what:'第 '+(i+1)+' 次比第 '+(j+1)+' 次慢了约 '+(gap/1000).toFixed(1)+' 秒。刻意停顿可以保留。',tip:cue};
    }
    if(kind==='uncertain' && c.length>=2){
      // End-to-end spacing includes rest between reps. Never describe it
      // as the duration of a repetition or use it to diagnose a fault.
      const mean=(c.at(-1).end-c[0].end)/(c.length-1);
      const text=c.length===2?'两次回位相隔约 ':'平均每隔约 ';
      const interval=(mean/1000).toFixed(1).replace(/\.0$/,'');
      const what=text+interval+(c.length===2?' 秒':' 秒回位一次')+'，含中间休息。';
      return {i,at:c[i].bottom,what,tip:cue};
    }
    return {i:c.length-1,at:c.at(-1).bottom,
      what:c.length===1?'只录到一次完整动作，还不能比较前后变化。':'这组'+(push||pull?'屈肘':'屈膝')+'幅度和节奏都比较接近。',tip:cue};
  }
  // A reminder is private to this device. Never copy it into a log or the voice bridge.
  function reminder(name,idea=''){
    if(!supports(name))return;
    const key='fitness-movement-note-v1/'+name;
    let saved;
    try{saved=localStorage.getItem(key)||'';}catch{if(!idea)return;saved='';}
    if(!saved && !idea)return;
    const box=element('section','move-note');
    const head=element('b','',name+' · 下次提醒');
    const body=element('p'),status=element('small');
    status.setAttribute('role','status');
    const edit=button('','',()=>{
      const field=element('textarea');
      field.rows=3;field.maxLength=120;field.value=saved||idea;
      field.setAttribute('aria-label',name+'的练前提醒');
      const save=button('','保存提醒',()=>write(field.value.trim()));
      save.className='note-save';
      field.oninput=()=>{save.disabled=!field.value.trim() || field.value.trim()===saved;};
      field.oninput();
      const back=button('','取消',()=>{show();edit.focus();});
      const actions=element('div','note-actions');
      actions.append(save,back);
      if(saved){
        const clear=button('','移除提醒',()=>{
          if(clear.dataset.confirm)write('');
          else{clear.dataset.confirm='yes';clear.textContent='确认移除';}
        });
        actions.append(clear);
      }
      status.textContent='最多 120 字，只在本机记组前显示。';
      box.replaceChildren(head,field,actions,status);
      field.focus();
    });
    function write(value){
      try{
        if((localStorage.getItem(key)||'')!==saved){
          status.textContent='提醒已在其他页面改动，请重新打开后再编辑。';return;
        }
        if(value)localStorage.setItem(key,value);
        else localStorage.removeItem(key);
      }catch{status.textContent='本机暂时无法保存，请稍后再试。';return;}
      saved=value;
      if(!value && !idea){box.remove();return;}
      show();
      status.textContent=value?'已保存，下次练这个动作时显示。':'已移除提醒。';
    }
    function show(){
      body.textContent=saved||idea;
      edit.textContent=saved?'编辑提醒':'留给下次练';
      status.textContent='';
      box.replaceChildren(head,body,edit,status);
    }
    show();
    return box;
  }

  function focusFor(moments){
    const latest=new Map();
    for(const m of moments){
      if(!m.info.issue)continue;
      const last=latest.get(m.name);
      if(!last || last.number<m.number)latest.set(m.name,m);
    }
    let best;
    for(const last of latest.values()){
      const same=moments.filter(m=>m.name===last.name && m.info.issue===last.info.issue);
      if(best && (best.count>same.length || (best.count===same.length && best.last.number>last.number)))continue;
      const first=same.reduce((a,b)=>a.number<b.number?a:b);
      best={last,count:same.length,first:first===last?null:first};
    }
    return best;
  }
  function highlight(index,moments){
    const best=focusFor(moments);
    if(!best)return;
    const {first,last,count}=best;
    const panel=element('section','report-focus');
    const head=element('div','focus-title');
    head.append(element('b','','先看这处 · '+last.name));
    if(count>1)head.append(element('small','',count+' 段有相同提示'));
    const links=element('div','focus-links');
    for(const moment of [first,last].filter(Boolean)){
      const label='第 '+moment.number+' 段 · 第 '+(moment.info.i+1)+' 次';
      const jump=button('',label,()=>moment.replay());
      jump.setAttribute('aria-label','回看'+label);
      links.append(jump);
      // Leave comparison and timing controls in the row, without a second copy of the same cue.
      for(const child of moment.panel.querySelectorAll('.coach-found,.coach-tip,.cue-jump'))child.remove();
    }
    panel.append(head,element('p','',last.info.finding),element('p','focus-tip','下次试试　'+last.info.tip),links);
    index.before(panel);
  }

  function coaching(host,review,seek){
    const info=feedback(review);
    const tip=element('p','coach-tip');
    tip.append(element('b','','下一组'),document.createTextNode(info.tip));
    const jump=button('','回看第 '+(info.i+1)+' 次',()=>seek(info.at));
    jump.className='cue-jump';
    host.append(element('p','coach-found',info.what),tip,jump);
    return info;
  }
  function savedReview(entry){
    if(!entry?.motionReview || !Array.isArray(entry.returnMarksMs))return;
    const r=entry.motionReview,range=entry.reviewRangeMs??null;
    if(range!==null && !Array.isArray(range))return;
    const times=entry.returnMarksMs.filter(ms=>!range || (ms>=range[0] && ms<=range[1]));
    if(valid(r,entry.name,times,Number(entry.amount),range))return r;
  }
  function summary(group,entry,play,url,blob){
    const r=savedReview(entry);
    if(!r)return;
    const panel=element('section','motion-summary');
    panel.append(element('b','','动作回顾 · '+entry.amount+' 次'));
    const seek=(ms,showTip=false)=>{
      play.click();
      const video=dialog.querySelector('video');
      const go=()=>{
        if(!dialog.open || !dialog.contains(video))return;
        video.pause();
        if(showTip && info.issue && replayFor.get(video)?.(r,info))return;
        video.currentTime=ms/1000;
      };
      if(video.readyState)go();else video.addEventListener('loadedmetadata',go,{once:true});
    };
    const info=coaching(panel,r,t=>seek(t,true));
    const more=element('details','coach-details'),buttons=element('div','count-times');
    r.cycles.forEach((c,i)=>buttons.append(button('', '第 '+(i+1)+' 次 · '+((c.end-c.start)/1000).toFixed(1)+' 秒',()=>seek(c.bottom))));
    more.append(element('summary','','每次用时和最低点'),buttons,element('small','',r.movement==='杠铃卧推'?'点一次看杠铃最低点。仅按杠铃轨迹估算时间。':'点一次看屈曲最深的画面。时间和角度为录像估算。'));
    panel.append(more);
    if(r.cycles.length>=2 && url){
      const compare=button('','两次对照',()=>RepCompare.open(group,url,r,blob));
      compare.className='compare-open';
      panel.append(compare);
    }
    group.append(panel);
    if(info.issue && !r.range && entry.sets===1 && entry.unit==='次')
      return {name:entry.name,info,panel,replay:()=>seek(info.at,true)};
  }

  function mount({video,form,bar,range,clock,row,repeatLoad,hasMarks,canReplace=()=>false,apply}){
    const panel=element('section','clip-count'),note=element('p','count-note');
    note.setAttribute('role','status');
    const movement=form.elements.movement;
    const start=button('count-start','分析这组',()=>begin(false));
    starters.set(start,begin);
    const cancel=button('count-cancel','取消',()=>reset('已取消，录像和记录未改动。'));
    const head=element('div','count-head'),area=element('div','count-area');
    const title=element('b','','动作分析');
    head.append(title,start,cancel);panel.append(head,note,area);bar.before(panel);
    const player=video;
    const tools=[player,...dialog.querySelectorAll('.clip-tools,.opening-jump')];
    // Keep a manual position across analysis, even if the user seeks
    // back to zero. Only a fresh, untouched player can be positioned.
    // Some MP4 tracks begin a frame past 0 (e.g. 41 ms).
    let active=null,touched=video.currentTime>.1 || !video.paused || video.seeking,focus=null;
    // The Android player's paused overlay covers the lifter. Show a small
    // transport below the decoded picture until the user plays or seeks.
    function leaveFocus(){
      if(!focus)return;
      clearTimeout(focus.timer);
      focus.strip?.remove();
      video.controls=focus.controls;
      video.classList.remove('cue-loading');
      panel.classList.remove('cue-ready');
      note.textContent='';
      focus=null;
    }
    function moved(){
      touched=true;
      if(focus && (!video.paused || Math.abs(video.currentTime-focus.at/1000)>.03))leaveFocus();
    }
    function playHere(event){
      if(!focus?.strip)return;
      event.preventDefault();leaveFocus();
      video.play().catch(()=>{}); // Native controls remain available if playback is blocked.
    }
    function positioned(){
      if(!focus || focus.strip || !video.paused || video.seeking || video.readyState<2 ||
          !panel.isConnected || (!focus.saved && panel.dataset.state!=='done') ||
          Math.abs(video.currentTime-focus.at/1000)>.03)return;
      clearTimeout(focus.timer);
      const strip=element('div','cue-transport'),play=button('','▶ 播放',playHere);
      const scrub=element('input'),label=element('span','',clock(focus.at));
      scrub.type='range';scrub.min='0';scrub.step='1';
      scrub.max=String(focus.limit);scrub.value=String(focus.at);
      scrub.setAttribute('aria-label','调整回看位置');
      scrub.setAttribute('aria-valuetext',label.textContent);
      scrub.oninput=()=>{
        label.textContent=clock(Number(scrub.value));
        scrub.setAttribute('aria-valuetext',label.textContent);
      };
      scrub.onchange=()=>{
        const at=Number(scrub.value);
        if(focus?.strip!==strip)return;
        leaveFocus();video.currentTime=at/1000;
        video.focus({preventScroll:true});
      };
      strip.append(play,scrub,label);
      (video.closest('.opening-review')||video).after(strip);
      focus.strip=strip;
      video.controls=false;
      video.classList.remove('cue-loading');
      panel.classList.add('cue-ready');
      note.textContent='已停在第 '+(focus.i+1)+' 次'+(focus.bottom?'最低点':'动作提示处');
    }
    function showFocus(review,limit,saved=false){
      const {i,at}=feedback(review);
      if(!(at>0 && at<limit && Number.isFinite(limit)))return false;
      leaveFocus();
      focus={i,at,limit,saved,bottom:at===review.cycles[i].bottom,controls:video.controls};
      note.textContent='正在定位第 '+(i+1)+' 次动作…';
      video.classList.add('cue-loading');
      // Some WebViews finish seeking before they have decoded the frame.
      // Reveal native controls after the spinner timeout, but retain this
      // target until playback, a different seek, a reset or an actual error.
      focus.timer=setTimeout(()=>{
        video.classList.remove('cue-loading');
        positioned();
        if(focus && !focus.strip)note.textContent='还在读取画面，可以先用播放器回看。';
      },2500);
      try{video.currentTime=at/1000;}catch{leaveFocus();return false;}
      return true;
    }
    let savedNote;
    replayFor.set(video,(review,info)=>{
      if(active || movement.value!==review.movement)return false;
      const limit=Number.isFinite(video.duration)?Math.round(video.duration*1000):review.cycles.at(-1).end;
      if(!showFocus(review,limit,true))return false;
      savedNote=reminder(review.movement,info.tip);
      if(savedNote)(video.closest('.opening-review')||video).after(savedNote);
      return true;
    });
    video.addEventListener('click',playHere);
    video.addEventListener('error',leaveFocus);
    video.addEventListener('play',moved);
    video.addEventListener('seeking',moved);
    const paintEvents=['seeked','loadeddata','canplay','timeupdate'];
    for(const event of paintEvents)video.addEventListener(event,positioned);
    function state(value){
      panel.dataset.state=value;panel.classList.remove('quick-review');
      const picking=value==='pick', idle=value==='idle'||value==='done';
      start.hidden=!idle;cancel.hidden=idle;
      for(const item of tools)item.hidden=picking;
      const opening=dialog.querySelector('.opening-jump');
      if(opening)opening.hidden=picking;
      if(video.parentElement?.classList.contains('opening-review'))video.parentElement.hidden=picking;
    }
    function release(){
      if(!active)return;
      const job=active;active=null;
      clearTimeout(job.pickTimeout);job.controller.abort();job.worker?.terminate();job.helper?.terminate();job.helper=null;
      job.source.pause();job.source.removeAttribute('src');job.source.load();
      job.canvas.width=job.canvas.height=0;
    }
    function reset(message){
      savedNote?.remove();savedNote=null;
      leaveFocus();release();area.replaceChildren();state('idle');panel.hidden=!supports(movement.value);
      title.textContent='动作分析';start.textContent='分析这组';
      note.textContent=message||(movement.value==='杠铃卧推'?'在本机跟踪杠铃升降。请用固定机位，选杠铃两端都入镜的录像。':'核对本人后在本机数次数，录像不上传。');
    }
    const change=()=>reset();
    const hide=()=>{if(document.hidden && active)reset('已暂停。回到本页后可以重新分析。');};
    const observer=new MutationObserver(()=>{if(!panel.isConnected)dispose();});
    observer.observe(dialog,{childList:true});
    function dispose(){
      replayFor.delete(video);
      leaveFocus();
      video.removeEventListener('click',playHere);
      video.removeEventListener('error',leaveFocus);
      video.removeEventListener('play',moved);
      video.removeEventListener('seeking',moved);
      for(const event of paintEvents)video.removeEventListener(event,positioned);
      observer.disconnect();release();movement.removeEventListener('change',change);
      document.removeEventListener('visibilitychange',hide);
      detachClose();
    }
    movement.addEventListener('change',change);
    document.addEventListener('visibilitychange',hide);
    const detachClose=onDialogClose(panel,dispose);
    reset();

    function result(job,data,stop){
      if(job!==active)return;
      const review={movement:job.name,range:range.read(),cycles:data.cycles,from:job.from};
      const bench=job.name==='杠铃卧推';
      const partial=!!(stop||data.partial);
      const n=data.marks.length;
      const trusted=!partial && valid(review,job.name,data.marks,n,review.range);
      const limit=Math.round(job.source.duration*1000);
      const duration=((performance.now()-job.began)/1000).toFixed(1);
      release();area.replaceChildren();state('done');
      title.textContent=trusted?'完整回位 '+n+' 次':'需要核对';
      start.textContent=job.direct?'重新选人':'重新分析';
      note.textContent=trusted?'':(stop||data.reason||'未确认完整动作。')+
        (n?' 有 '+n+' 个回位可核对。':'')+' 请手动核对次数。';
      const times=element('div','count-times');
      const seek=t=>{range.stop();video.pause();video.currentTime=t/1000;video.scrollIntoView({block:'nearest'});};
      if(trusted){
        coaching(area,review,t=>{
          if(review.range){seek(t);return;}
          range.stop();video.pause();
          if(!showFocus(review,limit))seek(t);
          video.scrollIntoView({block:'nearest'});
        });
        // Seek only after a complete analysis. No autoplay, audio,
        // adoption or thumbnail files. Partial reviews stay manual.
        if(!touched && !review.range && video.paused && !video.seeking &&
            video.readyState>=1 && video.currentTime<=.1 && !video.error && !document.hidden){
          showFocus(review,limit);
        }
      }
      const detail=trusted?element('details','coach-details'):area;
      if(trusted){
        detail.append(element('summary','',bench?'推起和最低点时间':'回位时间和角度'));
        area.append(detail);
      }
      data.cycles.forEach((c,i)=>{
        const b=button('',(i+1)+' · '+clock(c.end),()=>seek(c.end));
        b.setAttribute('aria-label','第 '+(i+1)+' 次回位 '+clock(c.end));
        times.append(b);
      });
      if(n){
        const grid=element('div','motion-columns');
        const left=element('div'),right=element('div');
        left.append(element('small','','回位时间'),times);
        right.append(element('small','',bench?'杠铃最低点':kinds.get(job.name)==='squat'?'最低点 · 膝角':'最低点 · 肘角'));
        grid.append(left,right);detail.append(grid);
      }
      const bends=element('div','count-bottom');
      for(const [i,c] of data.cycles.entries()){
        const bend=button('',bench?clock(c.bottom):'约 '+c.angle+'°',()=>seek(c.bottom));
        bend.setAttribute('aria-label','查看第 '+(i+1)+' 次最低点'+(bench?' '+clock(c.bottom):'，约 '+c.angle+' 度'));
        bends.append(bend);
      }
      if(n){
        area.querySelector('.motion-columns').lastChild.append(bends);
        detail.append(element('small','',(bench?'点时间回看杠铃位置。未判断关节角度或臀部离凳。':'点数字回看。角度受机位影响。')+'分析用时 '+duration+' 秒。'));
        if(job.from>(review.range?.[0]??0)+30)area.append(element('small','','分析起点 '+clock(job.from)+'，此前的画面未计入。'));
      }
      if(job.at!=null)area.append(button('count-break','查看中断处 '+clock(job.at),()=>seek(job.at)));
      if(!stop && data.partial && Number.isSafeInteger(data.pendingBottom) && data.pendingBottom>=job.from){
        const label=job.name==='高位下拉'?'回看末次下拉':kinds.get(job.name)==='squat'?'回看末次下蹲':'回看末次下放';
        area.append(button('count-pending',label+' '+clock(data.pendingBottom),()=>seek(data.pendingBottom)));
      }
      if(!trusted)return;
      const replacing=hasMarks() && canReplace() && !review.range;
      if(hasMarks()&&!replacing){area.append(element('small','','已有回位标记，已保留原记录。'));return;}
      const {target,reps,kg}=form.elements;
      const quick=()=>!review.range && row.subjectHint && !row.imported && row.label===movement.value &&
        !movement.disabled && target.options.length===1 && target.value==='new' &&
        !reps.value && !kg.value && !hasMarks() && !form.querySelector('[type=submit]').disabled;
      const simple=quick();
      const previous=simple && job.direct && repeatLoad?.name===job.name ? repeatLoad.read() : null;
      const adopt=button('count-apply',simple?(previous===null?'改次数或填重量':'改次数或重量'):(replacing?'替换旧标记，采用 ':'采用 ')+n+' 次',()=>save(false));
      function save(now){
        if(now && !quick()){reset('这组已有改动，请核对后保存。');return;}
        if(previous!==null && (!quick() || repeatLoad.read()!==previous)){
          reset('上组记录已变化，请重新核对次数和重量。');return;
        }
        if(movement.value!==job.name || !apply(review,replacing,job.direct===true)){
          adopt.disabled=true;note.textContent='已保留原标记，请手动核对。';return;
        }
        if(previous!==null)kg.value=String(previous);
        reset('核对动作和组别后保存。');
        title.textContent='已采用 '+n+' 次';
        start.textContent='重新分析';
        form.scrollIntoView({block:'nearest'});
        if(now){
          if(previous!==null)repeatLoad.confirming=true;
          try { form.requestSubmit(); }
          finally { if(previous!==null)repeatLoad.confirming=false; }
        }
        else reps.focus({preventScroll:true});
      }
      if(simple){
        panel.classList.add('quick-review');
        const onward=form.querySelector('#review-next');
        const label=previous!==null?'沿用上组 '+previous+' kg，记 '+n+' 次':onward?'保存这组，继续下一段':'保存这组 · '+n+' 次';
        const action=button('count-save',label,()=>{
          if(onward)onward.checked=true;
          save(true);
        });
        area.append(action);
        if(onward)area.append(button('count-only','只保存这组',()=>{onward.checked=false;save(true);}));
      }
      area.append(adopt);
      panel.scrollIntoView({block:'nearest'});
    }
    async function begin(verified){
      if(active || !supports(movement.value))return;
      reset();range.stop();video.pause();
      const source=element('video'), canvas=element('canvas'),controller=new AbortController();
      const job=active={source,canvas,controller,name:movement.value};
      const bench=job.name==='杠铃卧推';
      const alive=()=>active===job && dialog.open && panel.isConnected && !document.hidden && job.name===movement.value;
      const check=()=>{if(!alive())throw Error('cancelled');};
      const fail=()=>{if(active===job)reset('暂时无法分析。请检查网络或录像格式，也可以直接手动记次数。');};
      function wait(setup,ms=10000){
        check();
        return new Promise((resolve,reject)=>{
          let clean;
          const signal=controller.signal,abort=()=>finish(null,true);
          const timer=setTimeout(abort,ms);
          function finish(value,error=false){
            clearTimeout(timer);signal.removeEventListener('abort',abort);clean?.();
            if(error || !alive())reject(Error('interrupted'));else resolve(value);
          }
          signal.addEventListener('abort',abort,{once:true});
          try{clean=setup(finish,abort);}catch{abort();}
        });
      }
      const media=(event,fn)=>wait((ok,no)=>{
        source.addEventListener(event,ok);source.addEventListener('error',no);fn();
        return ()=>{source.removeEventListener(event,ok);source.removeEventListener('error',no);};
      });
      const send=(type,options={},worker=job.worker)=>wait((ok,no)=>{
        worker.onmessage=({data})=>data.failed?no():ok(data);
        worker.onerror=e=>{e.preventDefault();no();};
        worker.onmessageerror=no;
        const stamp=type==='sample'?job.readFrame?.stamp?.(options.image):undefined;
        // The optional helper receives a clone. The stamped original stays
        // available for ordinary analysis if the helper stalls or fails.
        worker.postMessage({type,kind:kinds.get(job.name),...options,stamp},options.image && type!=='infer'?[options.image]:[]);
        return ()=>{worker.onmessage=null;worker.onerror=null;worker.onmessageerror=null;};
      },type==='infer'?900:type==='init'?45000:9000);
      function stopHelper(){
        job.helper?.terminate();job.helper=null;job.warm=false;
      }
      async function warmHelper(from){
        if(bench || end-from<4 || !(navigator.hardwareConcurrency>=4 && navigator.deviceMemory>=4))return;
        try{
          job.helper=new Worker('./review-worker.js');
          const response=await send('init',{},job.helper);
          if(!alive() || !response.ready)stopHelper();
          else job.warm=true;
        }catch{stopHelper();}
      }
      let end;
      async function decode(time){
        check();
        if(job.readFrame){
          const frame=await job.readFrame(time);
          if(!alive()){frame?.close();throw Error('cancelled');}
          if(frame)return frame;
        }
        const target=Math.min(time+1/96,end-.0002);
        if(Math.abs(target-source.currentTime)>.0001) {
          if(globalThis.trainingSeek)await globalThis.trainingSeek(source,target,controller.signal);
          else await media('seeked',()=>{source.currentTime=target;});
        }
        check();
        if(source.readyState<2 || Math.abs(source.currentTime-target)>.04)throw Error('seek');
        canvas.getContext('2d',{alpha:false,willReadFrequently:true}).drawImage(source,0,0,canvas.width,canvas.height);
        const image=await createImageBitmap(canvas);
        if(!alive()){image.close();throw Error('cancelled');}
        return image;
      }
      async function snapshot(time,type,retryLast=false){
        return send(type,{time,image:await decode(time),retryLast});
      }
      async function count(index,from){
        try{
          check();clearTimeout(job.pickTimeout);state('count');area.replaceChildren();job.began=performance.now();job.from=Math.round(from*1000);
          const progress=element('progress');progress.max=end-from;progress.value=0;area.append(progress);
          await send('select',{index,kind:kinds.get(job.name)});
          job.readFrame=globalThis.trainingSequence?.(source,canvas,end,controller.signal,row.blob,from);
          let stop='', pending, last;
          void warmHelper(from);
          async function prefetch(time,parallel,previousPTS){
            const image=await decode(time);
            const pts=job.readFrame?.stamp?.(image)?.pts;
            let prepared;
            // The ordered worker alone decides whether a held picture can
            // bridge these two timestamps. No second inference is needed.
            if(parallel && job.warm && (pts==null || pts!==previousPTS)){
              try{prepared=await send('infer',{time,image},job.helper);}
              catch{stopHelper();}
            }
            return {image,prepared,pts};
          }
          for(let k=1;from+k/8<end-.002;k++){
            const t=from+k/8;
            // At most one future frame. A retry discards it before seeking
            // off the grid. Only the main worker decides whom to follow.
            const next=pending?await pending:await prefetch(t,false);
            if(!next)throw Error('decode');
            const {image,prepared}=next;
            if(!alive()){image.close();throw Error('cancelled');}
            last=t;
            const answer=send('sample',{time:t,image,prepared});
            const future=from+(k+1)/8;
            pending=future<end-.002?prefetch(future,!prepared,next.pts).catch(()=>null):null;
            let verdict;
            try{verdict=await answer;}
            catch(e){pending?.then(frame=>frame?.image.close());throw e;}
            if(!verdict.ok && pending){
              (await pending)?.image.close();pending=null;
            }
            for(const dt of [1/24,2/24]){
              if(!verdict.retry || t+dt>=end-.002)break;
              last=t+dt;
              verdict=await snapshot(last,'sample',dt===2/24);
            }
            if(!verdict.ok){
              stop=verdict.stop||'没能确认是同一个人，计数已停止。请回看中断处。';
              job.at=Math.round(t*1000);break;
            }
            progress.value=t-from;
            if(k===1 || k%4===0)note.textContent='正在看 '+clock(Math.round(t*1000))+' / '+clock(Math.round(end*1000));
          }
          let data=await send('finish');
          if(!stop && data.pendingBottom!=null && !range.read() && job.readFrame?.terminal){
            const tail=await job.readFrame.terminal(last);
            if(!alive()){tail?.image.close();throw Error('cancelled');}
            if(tail){
              // Reuse the selected person's tracker and both limb histories.
              // A failed optional observation cannot erase earlier marks.
              try {
                if((await send('sample',tail)).ok){
                  const confirmed=await send('finish');
                  // The last picture may corroborate a prior extension,
                  // never establish the first upright instant on its own.
                  if(!confirmed.partial && confirmed.marks.at(-1)===Math.round(last*1000) &&
                      confirmed.marks.length===data.marks.length+1 &&
                      data.marks.every((v,i)=>confirmed.marks[i]===v) &&
                      confirmed.cycles.at(-1).bottom===data.pendingBottom)data=confirmed;
                }
              }catch{check();}
            }
          }
          check();result(job,data,stop);
        }catch{fail();}
      }
      function choose(options,from){
        if(bench){
          state('pick');title.textContent='绿线是你的杠铃吗？';
          const [x,y,x2,y2]=options[0].guide;
          const g=canvas.getContext('2d'),w=canvas.width,h=canvas.height;
          g.save();g.lineCap='round';g.strokeStyle='#d7f85b';
          g.lineWidth=Math.max(2,w/180);g.shadowColor='#111';g.shadowBlur=3;
          g.beginPath();g.moveTo(x*w,y*h);g.lineTo(x2*w,y2*h);g.stroke();g.restore();
          const image=element('div','count-image');image.append(canvas);
          const ok=button('count-confirm','是我的杠铃，开始分析',()=>{
            if(active===job && panel.dataset.state==='pick')count(0,from);
          });
          note.textContent='从 '+clock(Math.round(from*1000))+' 开始，只看杠铃升降。确认手臂已伸展，绿线贴着杠铃。对不上请取消后选段。';
          area.append(image,ok);panel.scrollIntoView({block:'nearest'});
          job.pickTimeout=setTimeout(()=>{if(active===job && panel.dataset.state==='pick')reset('确认超时，预览已收起。');},60000);
          return;
        }
        const hint=row.subjectHint;
        // A solo detection must not override a conflicting opening position.
        // Count competing boxes before checking who can be selected.
        const atOpening=hint && Math.abs(row.subjectHintMs-from*1000)<=65;
        const matches=atOpening ? options.map(({box:b},i)=>{
          if(!b)return -1;
          const dx=b.x+b.width/2-hint.x-hint.width/2,dy=b.y+b.height/2-hint.y-hint.height/2;
          const ratio=(a,b)=>Math.min(a,b)/Math.max(a,b);
          return Math.hypot(dx,dy)<.28*hint.height &&
            Math.abs(dx)<Math.min(.05,.35*Math.min(hint.width,b.width)) &&
            ratio(hint.height,b.height)>.72 && ratio(hint.width,b.width)>.58 ? i : -1;
        }).filter(i=>i>=0):[];
        const suggestion=matches.length===1 && options[matches[0]].selectable ? matches[0] : null;
        if(verified && !row.imported && job.name===row.label && !range.read() && !hasMarks() &&
           options.length===1 && suggestion===0 && Math.abs(row.subjectHintMs-from*1000)<1){
          job.direct=true;
          title.textContent='已核对开录位置';
          note.textContent='正在本机分析，需要换人可取消重选。';
          count(0,from);
          return;
        }
        state('pick');title.textContent='哪一位是你？';
        const image=element('div','count-image');image.append(canvas);
        const confirm=button('count-confirm','是我，开始分析',()=>{
          if(picked!==null && active===job && panel.dataset.state==='pick')count(picked,from);
        });
        let picked=null;
        const boxes=[];
        const timing=' 从 '+clock(Math.round(from*1000))+' 开始，请确认还没开始第一次动作。';
        function pick(index){
          picked=index;confirm.disabled=index===null;
          if(index!==null)note.textContent='已选 '+(index+1)+' 号，请核对绿框。'+timing;
          boxes.forEach(b=>b.setAttribute('aria-pressed',String(Number(b.dataset.person)===index)));
        }
        options.forEach(({box,selectable},i)=>{
          if(!box)return;
          const b=button('',String(i+1),()=>pick(i));
          b.dataset.person=i;b.disabled=!selectable;
          b.setAttribute('aria-label','选择画面中第 '+(i+1)+' 人');
          Object.assign(b.style,{left:100*box.x+'%',top:100*box.y+'%',width:100*box.width+'%',height:100*box.height+'%'});
          image.append(b);boxes.push(b);
        });
        pick(hint?suggestion:options.length===1 && options[0].selectable?0:null);
        const prompt=atOpening?'位置和开录时对不上，请点自己的编号。':'请点自己的编号。';
        note.textContent=(picked===null?prompt:hint?'已按开录位置预选，请核对绿框。':'确认绿框里是你。')+timing;
        area.append(image,confirm);panel.scrollIntoView({block:'nearest'});
        job.pickTimeout=setTimeout(()=>{
          if(active===job && panel.dataset.state==='pick')reset('长时间未确认，选人画面已收起。');
        },60000);
      }
      state('loading');note.textContent=bench?'正在本机寻找杠铃…':'正在准备本机识别，首次需下载约 16 MB…';
      try{
        source.preload='auto';source.muted=true;source.playsInline=true;
        // The decoder and the local model can warm up together. Only this
        // dialog owns them. Do not submit a frame until both are ready.
        async function openMovie(){
          await media('loadeddata',()=>{source.src=video.currentSrc||video.src;});
          if(!Number.isFinite(source.duration))await media('seeked',()=>{source.currentTime=1e8;});
        }
        job.worker=new Worker('./review-worker.js');
        await Promise.all([openMovie(),send('init')]);
        check();
        const bounds=range.read();
        const from=bounds?bounds[0]/1000:0;
        end=bounds?Math.min(bounds[1]/1000,source.duration):source.duration;
        if(!Number.isFinite(end) || end-from>180.2 || end-from<.5){
          reset('选一段 0.5 秒到 3 分钟的录像再试。');return;
        }
        const scale=Math.min(1,720/Math.max(source.videoWidth,source.videoHeight));
        canvas.width=Math.round(source.videoWidth*scale);canvas.height=Math.round(source.videoHeight*scale);
        const saved=row.subjectHintMs/1000;
        const attempts=[0,.25,.5,1,2,3,4,5,6,7,8].map(d=>from+d);
        if(row.subjectHint && saved>=from && saved<end-.5 && saved-from<=1)attempts.unshift(saved);
        for(const t of attempts){
          if(t>end-.5)continue;
          const {options}=await snapshot(t,'preview');
          if(options.some(p=>p.selectable)){choose(options,t);return;}
        }
        reset(bench?'没看清整根杠铃。请选两端都入镜、从推起位置开始的片段，或手动记次数。':'起始画面没能分清人物。请选到身体清楚、动作开始前的画面再试。');
      }catch{fail();}
    }
    return {reset};
  }
  return {supports,valid,savedReview,mount,startReview,summary,feedback,reminder,highlight,focusFor,check:name=>checks.get(name)};
})();

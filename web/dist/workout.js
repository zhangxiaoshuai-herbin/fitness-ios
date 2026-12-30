'use strict';

const FitnessWorkout = (() => {
  const draftKey = 'fitness-workout-draft-v1';
  const resultKey = 'fitness-workout-result-v1';
  let draft;
  let draftSnapshot;
  let temporaryOnly=false;
  let selectedResult, legacyResult;
  let resultReturn = 'today';

  function read(key) {
    try { return JSON.parse(sessionStorage.getItem(key)); }
    catch { return null; }
  }

  function saveSession(key,value) {
    try {
      if (value===null) sessionStorage.removeItem(key);
      else sessionStorage.setItem(key,JSON.stringify(value));
    } catch {
      // Browsers with storage disabled can still keep the workout in this tab.
    }
  }

  function decodeDraft(raw) {
    try {
      const value=JSON.parse(raw);
      if (typeof value?.id!=='string' || typeof value.name!=='string' || typeof value.date!=='string' ||
          !Array.isArray(value.entries) || !value.entries.length ||
          !value.entries.every(e=>e && typeof e.name==='string')) return null;
      if (!Number.isInteger(value.selected) || !value.entries[value.selected]) value.selected=0;
      for(const entry of value.entries){
        if(entry.untouched===true && String(entry.sets)==='1')entry.sets='0';
      }
      return value;
    } catch { return null; }
  }

  function save(key,value) {
    if (key!==draftKey) { saveSession(key,value); return true; }
    if (value===null)TrainingPhoto.release();
    try {
      const latest=localStorage.getItem(draftKey);
      if (latest!==draftSnapshot && draftSnapshot!==undefined) {
        draftSnapshot=latest; draft=decodeDraft(latest);
        render(); alertText('训练已在另一个页面更新，请继续当前记录。'); return false;
      }
      const raw=value===null?null:JSON.stringify(value);
      if (raw===null) localStorage.removeItem(draftKey);
      else localStorage.setItem(draftKey,raw);
      draftSnapshot=raw;
      temporaryOnly=false;
      saveSession(draftKey,null);
    } catch {
      temporaryOnly=true;
      saveSession(draftKey,value===null?null:{recoveryVersion:1,base:draftSnapshot??null,value});
      alertText('浏览器无法长期保存这次进度，请保留当前标签页。');
    }
    return true;
  }

  function current() {
    if (draft===undefined) {
      try { draftSnapshot=localStorage.getItem(draftKey); } catch { temporaryOnly=true; }
      const stored=decodeDraft(draftSnapshot);
      const legacy=read(draftKey);
      const fallback=legacy?.recoveryVersion===1 && legacy.base===(draftSnapshot??null)
        ? decodeDraft(JSON.stringify(legacy.value)) : null;
      draft=fallback || stored || decodeDraft(JSON.stringify(legacy));
      if (draft && data.logs.some(log=>log.id===draft.id)) {
        draft=null; save(draftKey,null);
      } else if (draft && (!stored || fallback)) save(draftKey,draft);
    }
    return draft;
  }

  // A second tab can finish/discard a workout before its storage event
  // reaches this camera. Recheck at permission, recording and save boundaries.
  function acceptsRecording(id) {
    if (!id || current()?.id!==id || data.logs.some(log=>log.id===id)) return false;
    if (temporaryOnly) return true;
    try {
      const latest=localStorage.getItem(draftKey);
      return latest!==null && (latest===draftSnapshot || decodeDraft(latest)?.id===id);
    } catch { return false; }
  }

  const refreshAfterEdit=()=>{
    if(!dialog.open && ['today','feed','result','profile','week-review','train'].includes(page()))render();
  };
  window.addEventListener('storage',event=>{
    if(event.key!==draftKey && event.key!==storageKey && event.key!==null) return;
    if(event.key===storageKey || event.key===null) {
      try { data={...defaults,...JSON.parse(localStorage.getItem(storageKey)||'{}')}; } catch { FitnessCamera.checkWorkout(); return; }
    }
    const before=draftSnapshot;
    try { draftSnapshot=localStorage.getItem(draftKey); } catch { FitnessCamera.checkWorkout(); return; }
    if (before!==draftSnapshot || draft===undefined) draft=decodeDraft(draftSnapshot);
    TrainingPhoto.checkWorkout(draft?.id);
    FitnessCamera.checkWorkout();
    if(dialog.open && event.key!==draftKey){
      dialog.addEventListener('close',refreshAfterEdit,{once:true});
    }
    if ((page()==='workout' && before!==draftSnapshot) || (page()==='today' && !dialog.open) ||
        (['result','profile','week-review','train','feed'].includes(page()) && !dialog.open && event.key!==draftKey)) render();
  });

  const catalog=()=>availableMovements().map(m=>({...m,...exercises.find(ex=>ex.name===m.name)}));
  function entryFor(name) {
    const item=catalog().find(ex=>ex.name===name) || exercises[0];
    return {name:item.name,sets:'0',amount:unitFor(item.name)==='秒'?'20':unitFor(item.name)==='分钟'?'15':'8',untouched:true};
  }

  const unitFor = name => availableMovements().find(m=>m.name===name)?.unit||'次';
  const maxAmountForUnit=unit=>unit==='秒'?3600:unit==='分钟'?240:999;
  const maxAmount=name=>maxAmountForUnit(unitFor(name));

  const restOptions=[0,30,60,90,120,180];
  const restPreference='fitness-rest-seconds-v1';
  function restSeconds(){
    if(restOptions.includes(draft?.restSeconds))return draft.restSeconds;
    try{
      const saved=localStorage.getItem(restPreference);
      if(saved!==null && restOptions.includes(Number(saved)))return Number(saved);
    }catch{}
    return 90;
  }
  function restControls(unit){
    const latest=draft.lastSet;
    const canUndo=latest && draft.entries[latest.index]?.name===latest.name && draft.entries[draft.selected]?.name===latest.name;
    return '<div class="rest-tools">'+
      (unit==='次'?'<label>组间休息<select id="rest-seconds" aria-label="组间休息">'+
        restOptions.map(s=>'<option value="'+s+'" '+(s===restSeconds()?'selected':'')+'>'+(s?s+' 秒':'关闭')+'</option>').join('')+'</select></label>':'')+
      (canUndo?'<button type="button" class="undo-last" id="undo-set" aria-label="撤销上一组，'+escape(latest.name)+'">撤销上一组</button>':'')+
      '</div><div class="rest-clock" id="rest-clock" hidden><div class="rest-time"><span role="timer"></span><small>组间休息</small></div>'+
      '<button type="button" data-rest="-15" aria-label="本次休息减少 15 秒">−15</button>'+
      '<button type="button" data-rest="15" aria-label="本次休息增加 15 秒">+15</button>'+
      '<button type="button" data-rest="0">跳过</button></div>';
  }
  let restTick;
  function updateRest(){
    clearTimeout(restTick);
    const clock=document.getElementById('rest-clock');
    if(!clock || !draft)return;
    const remaining=(draft.restEndsAt||0)-Date.now();
    if(!clock.hidden && draft.restEndsAt && remaining<=0 && !document.hidden && !dialog.open)alertText('休息结束');
    clock.hidden=!(remaining>0);
    if(clock.hidden || document.hidden)return;
    const seconds=Math.ceil(remaining/1000);
    clock.querySelector('[role=timer]').textContent=Math.floor(seconds/60)+':'+String(seconds%60).padStart(2,'0');
    // Update just the clock. Never replace or autosave an input on a tick.
    restTick=setTimeout(updateRest,(remaining-1)%1000+1);
  }
  document.addEventListener('visibilitychange',updateRest);
  window.addEventListener('pageshow',updateRest);
  function mountRest(form){
    const settings=form.querySelector('#rest-seconds');
    if(settings)settings.onchange=()=>{
      const seconds=Number(settings.value),prior=restSeconds(),now=Date.now();
      if(!form.isConnected || !restOptions.includes(seconds))return;
      const adjusted=draft.restEndsAt+(seconds-prior)*1000;
      draft.restEndsAt=seconds && draft.restEndsAt>now && adjusted>now?adjusted:null;
      draft.restSeconds=seconds;
      if(!save(draftKey,draft))return;
      try{localStorage.setItem(restPreference,String(seconds));}catch{alertText('休息设置只对本次训练有效。');}
      updateRest();
    };
    for(const control of form.querySelectorAll('[data-rest]'))control.onclick=()=>{
      const now=Date.now(),delta=Number(control.dataset.rest);
      if(!form.isConnected || !(draft.restEndsAt>now)){updateRest();return;}
      const adjusted=draft.restEndsAt+delta*1000;
      draft.restEndsAt=delta && adjusted>now?adjusted:null;
      if(save(draftKey,draft))updateRest();
    };
    const undo=form.querySelector('#undo-set');
    if(undo)undo.onclick=()=>{
      if(!form.isConnected || !draft.lastSet)return;
      const {index,name,created}=draft.lastSet,entry=draft.entries[index];
      if(entry?.name!==name || !(Number(entry.sets)>0))return;
      entry.sets=String(Number(entry.sets)-1);
      if(entry.sets==='0'){
        if(created && !entry.pendingSet && draft.entries.length>1){
          draft.entries.splice(index,1);
          if(draft.selected===index)draft.selected=Math.max(0,draft.entries.map(e=>e.name).lastIndexOf(name));
          else if(draft.selected>index)draft.selected--;
        }else{
          entry.untouched=true;
        }
      }
      delete draft.lastSet;
      draft.restEndsAt=null;
      if(save(draftKey,draft)){render();alertText('已撤销上一组 · '+name);}
    };
    updateRest();
  }

  function saveNewDraft(name,entries,details) {
    const next={
      id:globalThis.crypto?.randomUUID?.() || String(Date.now())+'-'+Math.random().toString(36).slice(2),
      restSeconds:restSeconds(),name,date:dayKey(new Date()),startedAt:new Date().toISOString(),entries,selected:0,...details
    };
    if(!save(draftKey,next))return false;
    draft=next;
    location.hash='workout';
    return true;
  }

  function start(plan,firstName) {
    if(current()){location.hash='workout';return;}
    const name=plan || actualPlan(dayIndex);
    const targets=firstName?null:WeekPlanner.details(dayIndex)?.entries;
    const withinPlan=!firstName && name!=='休息' && name!=='自由训练' &&
      !hasScheduledWorkout(data.logs.filter(log=>log.date===todayKey),name);
    const entries=targets?.length?targets.map(e=>({...e,sets:'0',kg:''})):[entryFor(firstName||exercises[0].name)];
    saveNewDraft(name==='休息'?'自由训练':name,entries,{
      fromPlan:!!targets?.length,withinPlan,
      ...(targets?.length?{planTargets:targets.map(e=>({...e,unit:unitFor(e.name)}))}:{})
    });
  }

  function repeatTargets(log) {
    if(!Array.isArray(log.entries)||!log.entries.length)return null;
    const units=new Map(availableMovements().map(m=>[m.name,m.unit]));
    const targets=[];
    for(const entry of log.entries){
      const unit=units.get(entry?.name);
      if(!unit || (entry.unit && unit!==entry.unit))return null;
      const sets=Number(entry.sets),amount=Number(entry.amount),kg=entry.kg==null||entry.kg===''?null:Number(entry.kg);
      if(!Number.isInteger(sets)||sets<1||sets>99 || !Number.isInteger(amount)||amount<1||amount>maxAmountForUnit(unit) ||
         (kg!=null && (!Number.isFinite(kg)||kg<0||kg>1000)))return null;
      targets.push({name:entry.name,sets,amount,unit,kg:unit==='次'?kg:null});
    }
    return targets;
  }

  function repeatWorkout(log) {
    if(current()){
      openDialog('已有一场训练进行中','<p>先完成这场训练，再从报告开启新的训练。</p><div class="actions">'+
        '<button type="button" class="button primary" id="resume-current-workout">继续当前训练</button></div>');
      dialog.querySelector('#resume-current-workout').onclick=()=>{dialog.close();location.hash='workout';};
      return;
    }
    const targets=repeatTargets(log);
    if(!targets)return;
    const entries=targets.map((entry,targetIndex)=>({...entry,targetIndex,sets:'0',kg:entry.kg??''}));
    saveNewDraft(log.name,entries,{withinPlan:false,planTargets:targets,repeatFrom:{id:log.id,date:log.date}});
  }

  function addMovement(name) {
    if(!availableMovements().some(m=>m.name===name))return;
    if(!current()){start('自由训练',name);return;}
    let index=draft.entries.map(e=>e.name).lastIndexOf(name);
    if(index<0){index=draft.entries.length;draft.entries.push(entryFor(name));}
    draft.selected=index;
    if(!save(draftKey,draft))return;
    if(page()==='workout')render();else location.hash='workout';
  }

  function returnLink(route,label) {
    return '<a class="focus-back" href="#'+route+'"><span aria-hidden="true">‹</span> '+label+'</a>';
  }

  function clipLink(id) {
    const clip=FitnessCamera.videoFor(id);
    if (!clip || clip.id) return '';
    return '<a class="button quiet compact" href="'+escape(clip.url)+'" download="训练录像.'+clip.ext+'">下载本次录像</a>';
  }

  function view() {
    if (!current()) return '<section class="app-page">'+returnLink('today','返回今天')+
      head('当前没有进行中的训练')+'</section>';
    const index=draft.selected;
    const row=draft.entries[index];
    const hasMultiple=draft.entries.length>1;
    const selectedExercise=catalog().find(item=>item.name===row.name) || exercises[0];
    const options=catalog().map(item=>'<option value="'+escape(item.name)+'" '+(item.name===row.name?'selected':'')+'>'+escape(item.name)+'</option>').join('');
    const names=draft.entries.map(entry=>entry.name);
    const tabs=hasMultiple?'<div class="exercise-tabs actions" aria-label="本次训练动作">'+draft.entries.map((entry,i)=>{
      const duplicate=names.indexOf(entry.name)!==names.lastIndexOf(entry.name);
      const batch=duplicate?' · 记录 '+names.slice(0,i+1).filter(name=>name===entry.name).length:'';
      return '<button type="button" class="button compact '+(i===index?'':'quiet')+'" data-entry="'+i+'" '+(i===index?'aria-current="true"':'')+'>'+escape(entry.name+batch)+'</button>';
    }).join('')+'</div>':'';
    const unit=unitFor(row.name);
    const candidate=draft.repeatFrom?draft.planTargets?.[row.targetIndex]:draft.planTargets?.find(e=>e.name===row.name && e.unit===unit);
    const target=candidate?.name===row.name && candidate.unit===unit?candidate:null;
    const visits=movementHistory(row.name);
    const recorded=draft.entries.filter(e=>e.name===row.name && Number(e.sets)>0);
    const setCount=recorded.reduce((n,e)=>n+Number(e.sets),0);
    const prior=visits[0]?.entries;
    let ordinal=setCount, previous;
    for(const entry of prior || []){
      previous=entry;
      if(ordinal<Number(entry.sets))break;
      ordinal-=Number(entry.sets);
    }
    const recent=recorded.at(-1);
    const suggestion=(Number(row.sets)===0 && target) || recent || previous || row;
    const next=row.pendingSet || suggestion;
    const weight=next.kg??'';
    return '<section class="app-page workout-page">'+returnLink('today','返回今天')+
      head(escape(draft.name),'本次训练 · '+escape(draft.date))+
      '<form id="workout-entry" class="form"><article class="panel vspace"><div class="section-heading workout-caption"><h2>动作记录</h2>'+
      (hasMultiple?'<button type="button" id="remove-exercise" class="button quiet compact">'+(names.filter(n=>n===row.name).length>1?'移除这批记录':'移除此动作')+'</button>':'')+'</div>'+tabs+
      (target?'<p class="muted">'+(draft.repeatFrom?'参考 '+escape(draft.repeatFrom.date)+' · ':'开练时的计划 · ')+escape(target.sets)+' 组 × '+escape(target.amount)+' '+escape(unit)+(target.kg!=null && target.kg!==''?' · '+escape(target.kg)+' kg':'')+'</p>':'')+
      '<label class="workout-move"><span>训练动作</span><select name="exercise">'+options+'</select></label>'+
      '<div class="set-heading"><strong id="recorded-summary">本动作已记 '+setCount+' 组</strong>'+
      '<button type="button" class="edit-active-set" '+(setCount?'':'hidden')+'>逐组更正</button></div>'+
      (recent?'<p class="muted">上一组 · '+escape(recent.amount)+' '+escape(unit)+(unit==='次' && recent.kg!=null && recent.kg!==''?' · '+escape(recent.kg)+' kg':'')+'</p>':'')+
      '<fieldset class="next-set-fields"><legend>第 '+(setCount+1)+' 组</legend><div class="two">'+
      '<label>'+(unit==='次'?'本组次数':'本组时长（'+escape(unit)+'）')+'<input form="next-set" name="nextAmount" type="number" inputmode="numeric" min="1" max="'+maxAmount(row.name)+'" step="1" required value="'+escape(next.amount)+'"></label>'+
      (unit==='次'?'<label>重量（kg）<input form="next-set" placeholder="选填" name="nextKg" type="number" inputmode="decimal" min="0" max="1000" step="any" value="'+escape(weight)+'"></label>':'')+
      '</div><button type="submit" form="next-set" class="button primary" id="record-set">记一组</button></fieldset>'+
      restControls(unit)+
      '<details id="batch-set"><summary>批量记组与更正</summary><div class="two">'+
      '<label>这批组数<input name="sets" type="number" inputmode="numeric" min="0" max="99" step="1" required value="'+escape(row.sets)+'"></label>'+
      '<label>每组'+(unit==='次'?'次数':'时长（'+unit+'）')+'<input name="amount" type="number" inputmode="numeric" min="1" max="'+maxAmount(row.name)+'" step="1" required value="'+escape(row.amount)+'"></label></div>'+
      (unit==='次'?'<label>这批每组重量（kg，选填）<input name="kg" type="number" inputmode="decimal" min="0" max="1000" step="any" value="'+escape(row.kg??'')+'"></label>':'')+
      '</details>'+
      (visits.length?'<div class="workout-history"><p class="muted">上次第 '+Math.min(setCount+1,visits[0].dose.sets)+' 组 · '+
        escape(previous.amount)+' '+escape(unit)+(unit==='次' && previous.kg!=null && previous.kg!==''?' · '+escape(previous.kg)+' kg':'')+'</p>'+
        '<button type="button" id="workout-history" class="button quiet compact">查看动作历史（'+visits.length+' 次）</button></div>':'')+
      '<p class="muted movement-cue">'+escape(selectedExercise.cue)+'</p>'+
      '<div class="actions workout-aux"><button type="button" class="button quiet compact" id="add-exercise">添加动作</button>'+
      '<button type="button" class="button quiet compact" id="import-clip">从相册导入</button>'+
      '<input type="file" id="workout-file" accept="video/mp4,video/quicktime,video/webm,video/x-m4v,.mov,.m4v" hidden></div></article>'+
      (TrainingPhoto.hasReference(draft.id)?'<div class="workout-reference"><span>本次已拍照，下一组不用重拍</span><button type="button" id="workout-unlock">解除</button></div>':'')+
      '<div class="workout-actions actions"><button type="button" class="button quiet" id="workout-camera">拍摄这个动作</button>'+
      '<button type="submit" class="button primary">完成训练</button>'+
      '<button type="submit" class="button quiet" id="workout-video-only" formnovalidate hidden disabled>仅用录像完成</button></div></form><form id="next-set"></form>'+
      '<div id="workout-clip">'+clipLink(draft.id)+'</div><p class="muted">'+
      (temporaryOnly?'当前进度仅保留在此标签页。':'自动保存在本机，回到「今天」可以接着练。')+
      '</p><button type="button" id="discard-workout" class="button quiet compact">放弃本次训练</button></section>';
  }

  function valid(entry) {
    const sets=Number(entry.sets), amount=Number(entry.amount);
    return catalog().some(item=>item.name===entry.name) && Number.isInteger(sets) && sets>=1 && sets<=99 &&
      Number.isInteger(amount) && amount>=1 && amount<=maxAmount(entry.name) &&
      (unitFor(entry.name)!=='次'||entry.kg==null||entry.kg===''||(Number.isFinite(Number(entry.kg))&&Number(entry.kg)>=0&&Number(entry.kg)<=1000));
  }

  // IndexedDB can remain blocked by a browser process or another tab. It must
  // not hold the manual log hostage or leave a video-only submit stuck forever.
  async function countClips(id) {
    let timer;
    try {
      const count=await Promise.race([
        FitnessClips.count(id),
        new Promise((_,reject)=>{timer=setTimeout(()=>reject(new Error('读取录像超时')),5000);})
      ]);
      if(!Number.isSafeInteger(count) || count<0)throw new Error('读取录像失败');
      return count;
    } finally {clearTimeout(timer);}
  }

  async function reconcileClipCount(id,finishedAt) {
    try {
      const count=await countClips(id);
      // A user may already be correcting sets or working in a second tab.
      // Only update this log's count and never recreate a removed workout.
      const latest=JSON.parse(localStorage.getItem(storageKey)||'null');
      const saved=latest?.logs?.find(item=>item.id===id && item.finishedAt===finishedAt);
      if(!saved || (saved.capturedClips||0)===count)return;
      const updated={...saved};
      if(count)updated.capturedClips=count;
      else delete updated.capturedClips;
      const logs=latest.logs.map(item=>item===saved?updated:item);
      if(!persist({...defaults,...latest,logs},{archive:false}))return;
      if(page()==='result' && selectedResult?.id===id && !dialog.open)render();
    } catch {
      // Manual entries are already saved. The report reads playable originals
      // independently and can still show them when the video store recovers.
    }
  }

  // Only the immediately following report can consume this request. Never
  // store it in history or localStorage, or reopen it on reload.
  let nextReview=null;
  function mount() {
    const form=document.querySelector('#workout-entry');
    if (!form || !current()) return;
    const row=draft.entries[draft.selected];
    const fields=form.elements;
    const note=ClipCount.reminder(row.name);
    if(note)form.querySelector('.workout-move').after(note);
    mountRest(form);
    const tab=form.querySelector('.exercise-tabs [aria-current=true]');
    if(tab)tab.parentElement.scrollLeft=tab.offsetLeft-tab.parentElement.offsetLeft-12;
    function sync() {
      row.sets=fields.sets.value;
      row.amount=fields.amount.value;
      if(fields.kg)row.kg=fields.kg.value;
      const saved=save(draftKey,draft);
      updateVideoFinish();
      return saved;
    }
    const videoFinish=form.querySelector('#workout-video-only');
    let finishing=false, clipCount=0, finishRecordedOnly=false;
    function manualEntries(){
      return !!draft?.entries.some(e=>Number(e.sets)>0 && !e.untouched);
    }
    function singleReview(){
      const clip=FitnessCamera.videoFor(draft?.id);
      return clipCount===1 && clip?.reviewable && !manualEntries() &&
        !draft.entries.some(entry=>entry.pendingSet) ? clip.id : null;
    }
    function updateVideoFinish(){
      videoFinish.hidden=!clipCount || manualEntries();
      videoFinish.disabled=finishing || videoFinish.hidden;
      const direct=!!singleReview();
      videoFinish.textContent=finishing?'正在确认录像…':direct?'完成训练并分析':'仅用录像完成';
      videoFinish.classList.toggle('primary',direct);
      videoFinish.classList.toggle('quiet',!direct);
      const several=clipCount>1 && !videoFinish.hidden && !draft.entries.some(entry=>entry.pendingSet);
      form.querySelector('.workout-actions [type=submit]').hidden=direct || several;
      if(several)videoFinish.className='button primary';
    }
    function refreshClips(){
      const id=current()?.id;
      if(!form.isConnected || !id)return;
      countClips(id).then(count=>{
        if(form.isConnected && current()?.id===id){clipCount=count;updateVideoFinish();}
      }).catch(()=>{if(form.isConnected && current()?.id===id)updateVideoFinish();});
    }
    form.addEventListener('fitness-refresh-clips',refreshClips);
    refreshClips();
    document.getElementById('discard-workout').onclick=()=>{
      const id=draft.id;
      openDialog('放弃本次训练？','<p>本次未完成的动作记录将被清除。</p><div class="actions">'+
        '<button type="button" class="button quiet" id="confirm-discard">放弃记录</button>'+button('继续训练','close','primary')+'</div>');
      document.getElementById('confirm-discard').onclick=()=>{
        dialog.close();
        if (current()?.id!==id || !save(draftKey,null)) return;
        draft=null; location.replace('#today');
      };
    };
    const nextForm=document.getElementById('next-set');
    const nextFields=nextForm.elements;
    function pendingValues(){
      return {amount:nextFields.nextAmount.value,kg:nextFields.nextKg?.value??''};
    }
    function appendSet(amount,kg){
      const name=row.name, previousLength=draft.entries.length;
      const last=draft.entries.filter(e=>e.name===name && Number(e.sets)>0).at(-1);
      const sameLoad=unitFor(name)!=='次' || ((row.kg??'')==='' ? kg==='' : kg!=='' && Number(row.kg)===Number(kg));
      delete row.pendingSet;
      if(Number(row.sets)===0){
        Object.assign(row,{sets:'1',amount,kg,untouched:false});
      }else if(!row.videoClipID && last===row && Number(row.amount)===Number(amount) && sameLoad && Number(row.sets)<99){
        row.sets=String(Number(row.sets)+1);
        row.untouched=false;
      }else{
        const entry={name,sets:'1',amount,kg,untouched:false};
        if(row.targetIndex!=null)entry.targetIndex=row.targetIndex;
        draft.entries.push(entry);
        draft.selected=draft.entries.length-1;
      }
      draft.lastSet={index:draft.selected,name,created:draft.entries.length>previousLength};
      const duration=restSeconds();
      draft.restEndsAt=unitFor(name)==='次' && duration>0?Date.now()+duration*1000:null;
      if(save(draftKey,draft)){render();alertText('已记录一组');}
    }
    nextForm.onsubmit=event=>{
      event.preventDefault();
      if(!form.isConnected || !nextForm.reportValidity() || !form.reportValidity() || !sync())return;
      const values=pendingValues();
      appendSet(values.amount,values.kg);
    };
    form.oninput=event=>{
      if(event.target.form===nextForm){
        row.pendingSet=pendingValues();
        save(draftKey,draft);
        return;
      }
      if([fields.sets,fields.amount,fields.kg].includes(event.target)){
        row.untouched=false;
        if(event.target===fields.sets && draft.lastSet?.index===draft.selected){
          delete draft.lastSet;
          form.querySelector('#undo-set')?.remove();
          if(!Number(fields.sets.value)){draft.restEndsAt=null;updateRest();}
        }
        sync();
        const count=draft?.entries.filter(e=>e.name===row.name).reduce((n,e)=>n+(Number(e.sets)||0),0);
        const summary=form.querySelector('#recorded-summary');
        if(form.isConnected && summary){
          summary.textContent='本动作已记 '+count+' 组';
          form.querySelector('.edit-active-set').hidden=!(count>0);
          form.querySelector('.next-set-fields legend').textContent='第 '+(count+1)+' 组';
        }
      }
    };
    form.querySelector('.edit-active-set').onclick=()=>{
      if(form.reportValidity() && sync())editRecordedSets(row.name);
    };
    const batch=form.querySelector('#batch-set');
    if(row.videoClipID){
      // A video cannot turn into a batch when the next set has the same load.
      batch.hidden=true;
      for(const field of [fields.sets,fields.amount,fields.kg])if(field)field.readOnly=true;
    }
    batch.ontoggle=()=>{
      if(!batch.open && form.isConnected && form.checkValidity())render();
    };
    const historyButton=form.querySelector('#workout-history');
    if(historyButton)historyButton.onclick=()=>{
      if(!form.reportValidity() || !sync())return;
      const id=draft.id;
      const firstSet=row.untouched===true || Number(row.sets)===0;
      const unit=unitFor(row.name);
      showMovementHistory(row.name,unit,movementHistory(row.name),firstSet,entry=>{
        if(current()?.id!==id || draft.entries[draft.selected]!==row){
          dialog.close();render();alertText('训练记录已更新，请重新选择动作。');return;
        }
        const amount=String(entry.amount), kg=entry.kg==null?'':String(entry.kg);
        dialog.close();
        appendSet(amount,kg);
      });
    };
    fields.exercise.onchange=()=>{
      if(Number(row.sets)>0 || draft.planTargets || draft.entries.some(e=>e.name===fields.exercise.value)){
        addMovement(fields.exercise.value);
        return;
      }
      const previousUnit=unitFor(row.name);
      row.name=fields.exercise.value;
      delete row.kg;
      delete row.pendingSet;
      if (previousUnit!==unitFor(row.name)) row.amount=entryFor(row.name).amount;
      save(draftKey,draft);
      render();
    };
    form.querySelectorAll('[data-entry]').forEach(tab=>tab.onclick=()=>{
      if (!sync()) return;
      draft.selected=Number(tab.dataset.entry);
      save(draftKey,draft);
      render();
    });
    form.querySelector('#add-exercise').onclick=()=>{
      if (!form.reportValidity()) return;
      if (!sync()) return;
      openMovementLibrary();
    };
    const remove=form.querySelector('#remove-exercise');
    function removeSelected(){
      if(!form.isConnected || current()?.entries[draft.selected]!==row){
        alertText('训练已更新，请重新选择动作。');return;
      }
      if(draft.lastSet?.index===draft.selected){delete draft.lastSet;draft.restEndsAt=null;}
      else if(draft.lastSet?.index>draft.selected)draft.lastSet.index--;
      draft.entries.splice(draft.selected,1);
      draft.selected=Math.min(draft.selected,draft.entries.length-1);
      if(save(draftKey,draft))render();
    }
    if(remove)remove.onclick=()=>{
      if(!(Number(row.sets)>0) && !row.pendingSet){removeSelected();return;}
      const count=Number(row.sets);
      const detail=(count>0?'已记 '+count+' 组':'')+(row.pendingSet?(count>0?'，另有':'')+'一组未提交':'');
      openDialog('移除这批记录？','<p>'+escape(row.name)+' · '+detail+'。移除后无法恢复，其他记录会保留。</p>'+
        '<div class="actions">'+button('保留记录','close','quiet')+'<button type="button" class="button primary" id="confirm-remove">确认移除</button></div>');
      dialog.querySelector('#confirm-remove').onclick=()=>{dialog.close();removeSelected();};
    };
    const picker=form.querySelector('#workout-file');
    const owner=draft.id;
    const sameEntry=()=>form.isConnected && current()?.id===owner && draft.entries[draft.selected]===row;
    form.querySelector('#import-clip').onclick=()=>{
      if(!sameEntry() || !sync())return;
      picker.value='';picker.click();
    };
    picker.onchange=()=>{
      const file=picker.files?.[0];
      if(!file || !sameEntry())return;
      FitnessClips.previewImport(file,owner,row.name,sameEntry,()=>{
        if(sameEntry()){refreshClips();mountClips();}
      });
    };
    const unlock=form.querySelector('#workout-unlock');
    if(unlock)unlock.onclick=()=>{
      if(!form.isConnected || !TrainingPhoto.hasReference(draft.id))return;
      TrainingPhoto.release();
      unlock.parentElement.remove();
      alertText('已清除本次穿着信息，已保存的录像不变。');
    };
    const cameraButton=form.querySelector('#workout-camera');
    if(cameraButton)cameraButton.onclick=()=>{
      if (!sync()) return;
      FitnessCamera.enterForWorkout(row.name,draft.id);
    };
    form.onsubmit=async event=>{
      event.preventDefault();
      if (!current() || !form.isConnected || finishing) return;
      if (!sync()) return;
      const videoOnly=event.submitter===videoFinish;
      const pending=draft.entries.filter(e=>e.pendingSet);
      if(!finishRecordedOnly && pending.length){
        const first=pending[0], snapshot=draftSnapshot;
        openDialog('还有未确认的组','<p>'+escape(first.name)+'有已填写但尚未记下的一组。'+
          (pending.length>1?'另有 '+(pending.length-1)+' 处待确认。':'')+'</p><div class="actions">'+
          '<button type="button" id="resume-pending-set" class="button primary">回到待记的一组</button>'+
          (videoOnly?'<button type="button" id="finish-recorded-sets" class="button quiet">放弃待记内容，仅保存录像</button>':
            manualEntries()?'<button type="button" id="finish-recorded-sets" class="button quiet">仅保存已记组</button>':'')+'</div>');
        const stillCurrent=()=>form.isConnected && draftSnapshot===snapshot && draft.entries.includes(first);
        dialog.querySelector('#resume-pending-set').onclick=()=>{
          dialog.close();
          if(!stillCurrent())return;
          draft.selected=draft.entries.indexOf(first);
          if(save(draftKey,draft)){render();document.querySelector('[name=nextAmount]')?.focus();}
        };
        const finish=dialog.querySelector('#finish-recorded-sets');
        if(finish)finish.onclick=()=>{
          dialog.close();
          if(!stillCurrent())return;
          finishRecordedOnly=true;
          try {
            if(videoOnly)form.requestSubmit(videoFinish);
            else form.requestSubmit();
          } finally {finishRecordedOnly=false;}
        };
        return;
      }
      if(videoOnly && manualEntries())return;
      const id=draft.id, snapshot=draftSnapshot, finish=new Date();
      const requested=videoOnly && singleReview();
      let savedClips=clipCount;
      if(videoOnly){
        finishing=true;
        updateVideoFinish();
        try {savedClips=await countClips(id);}
        catch {
          if(form.isConnected && current()?.id===id)alertText('暂时无法读取录像，训练进度已保留，请稍后重试。');
          return;
        } finally {
          finishing=false;
          updateVideoFinish();
        }
      }
      if(!form.isConnected || current()?.id!==id || draftSnapshot!==snapshot || (videoOnly && manualEntries()))return;
      if(videoOnly && !savedClips){alertText('请先保存至少一段本次训练录像。');refreshClips();return;}
      try { data={...defaults,...JSON.parse(localStorage.getItem(storageKey)||'{}')}; } catch {}
      const unrecorded=entry=>String(entry.sets)==='0';
      const completed=videoOnly?[]:draft.entries.filter(entry=>!unrecorded(entry));
      if(!completed.length && !videoOnly){alertText('请先记录至少一组，再完成训练。');return;}
      const invalid=videoOnly?-1:draft.entries.findIndex(entry=>!unrecorded(entry) && !valid(entry));
      if (invalid!==-1) {
        draft.selected=invalid;
        save(draftKey,draft);
        render();
        document.querySelector('#workout-entry')?.reportValidity();
        return;
      }
      const entries=completed.map(entry=>({
        ...captureFields(entry),name:entry.name, sets:Number(entry.sets), amount:Number(entry.amount), unit:unitFor(entry.name),
        kg:unitFor(entry.name)==='次' && entry.kg!=null && entry.kg!==''?Number(entry.kg):null
      }));
      const started=typeof draft.startedAt==='string'?Date.parse(draft.startedAt):NaN;
      const log={id:draft.id,name:draft.name,date:draft.date,finishedAt:finish.toISOString(),
        ...(Number.isFinite(started) && started<=finish.getTime()?{startedAt:new Date(started).toISOString()}:{}),
        remainingMeals:MealDiary.remaining(finish),exercise:entries.map(entry=>entry.name).join('、'),
        ...workoutTotals(entries),entries,
        ...(typeof draft.withinPlan==='boolean'?{withinPlan:draft.withinPlan}:{}),
        ...(savedClips?{capturedClips:savedClips}:{}),
        ...(videoOnly && savedClips>1?{clipOrder:true}:{}),
        ...(Array.isArray(draft.planTargets)?{planTargets:draft.planTargets}:{}),
        ...(draft.repeatFrom?{repeatFrom:draft.repeatFrom}:{})};
      const savedLog=data.logs.find(item=>item.id===log.id);
      if (!savedLog) {
        const alreadyCounted=data.logs.some(item=>item.date===log.date && countsForRotation(item));
        const advance=data.mode==='rotation' && log.date===todayKey && countsForRotation(log) &&
          log.name===actualPlan(dayIndex) && !alreadyCounted;
        const rotation=advance ? (data.rotation+1)%3 : data.rotation;
        if (!persist({...data,logs:[log,...data.logs],rotation})) return;
      }
      nextReview=!savedLog && requested && savedClips===1 && requested===singleReview()
        ? {owner:id,clip:requested,verified:FitnessCamera.videoFor(id)?.verified===true} : null;
      draft=null;
      save(draftKey,null);
      showResult(savedLog || log,'today',true);
      if(!savedLog && !videoOnly)void reconcileClipCount(id,log.finishedAt);
    };
  }

  function resumeSummary() {
    const session=current();
    if(!session)return '';
    const name=session.entries[session.selected].name;
    const sets=session.entries.filter(e=>e.name===name && valid(e)).reduce((n,e)=>n+Number(e.sets),0);
    return sets?name+' · 已记 '+sets+' 组':'从'+name+'开始';
  }

  function workoutTotals(entries) {
    const sum=unit=>entries.filter(entry=>entry?.unit===unit)
      .reduce((total,entry)=>total+Number(entry.sets)*Number(entry.amount),0);
    return {sets:entries.reduce((total,entry)=>total+(Number(entry?.sets)||0),0),
      total:sum('次'),seconds:sum('秒'),minutes:sum('分钟')};
  }

  function showResult(log,route=page(),replace=false) {
    if (!log) return;
    const back=reportOrigin(route);
    let hash='#result';
    if(log.id){
      hash+='?'+new URLSearchParams({log:log.id,from:back});
    }else{
      // Older records predate stable identifiers. Keep their selection on this history entry.
      legacyResult={log,back};
      saveSession(resultKey,legacyResult);
    }
    if (replace) location.replace(hash);
    else location.hash=hash;
  }

  function doses(entries) {
    const grouped=new Map();
    for(const [index,e] of (Array.isArray(entries)?entries:[]).entries()){
      if(!e || typeof e.name!=='string' || !['次','秒','分钟'].includes(e.unit))continue;
      const sets=Number(e.sets),amount=Number(e.amount);
      if(!Number.isSafeInteger(sets)||sets<1||!Number.isSafeInteger(amount)||amount<1)continue;
      const key=JSON.stringify([movementNameKey(e.name),e.unit]);
      const d=grouped.get(key) || {name:e.name,unit:e.unit,sets:0,total:0,amounts:new Set(),loads:[],partial:false,groups:[]};
      const kg=e.kg!=null && e.kg!=='' && Number.isFinite(Number(e.kg))?Number(e.kg):null;
      d.groups.push({sets,amount,kg,index,videoClipID:e.videoClipID});
      d.amounts.add(amount);
      d.sets+=sets; d.total+=sets*amount;
      if(kg!=null)d.loads.push(kg);
      else d.partial=true;
      grouped.set(key,d);
    }
    return grouped;
  }

  function doseLabel(d,unit) {
    if(!d)return '未记组';
    let label=d.amounts.size===1 ? d.sets+' 组 × '+[...d.amounts][0]+' '+unit : d.sets+' 组，共 '+d.total+' '+unit;
    if(unit==='次' && d.loads.length){
      const low=Math.min(...d.loads), high=Math.max(...d.loads);
      label+=' · '+low+(low===high?'':'–'+high)+' kg'+(d.partial?'（部分组）':'');
    }
    return label;
  }

  // Older log keys use local calendar dates such as 2026-2-9.
  function localDay(value) {
    const match=/^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(value);
    if(!match)return NaN;
    const [,year,month,day]=match.map(Number);
    const date=new Date(year,month-1,day);
    return date.getFullYear()===year && date.getMonth()===month-1 && date.getDate()===day ? date.getTime() : NaN;
  }

  function priorLogs(log,history) {
    const end=Date.parse(log.finishedAt), day=localDay(log.date);
    return history.filter(item=>{
      if(!item || item===log || (log.id && item.id===log.id))return false;
      const finished=Date.parse(item.finishedAt);
      return Number.isFinite(end) && Number.isFinite(finished) ? finished<end : localDay(item.date)<day;
    }).sort((a,b)=>logTimestamp(b)-logTimestamp(a));
  }

  function logTimestamp(log) {
    const finished=Date.parse(log.finishedAt);
    return Number.isFinite(finished)?finished:localDay(log.date);
  }

  function movementHistory(name,unit=unitFor(name),start=draft) {
    const history=start?priorLogs({id:start.id,date:start.date,finishedAt:start.startedAt},data.logs):
      data.logs.filter(log=>log && logTimestamp(log)<=Date.now()).sort((a,b)=>logTimestamp(b)-logTimestamp(a));
    const key=movementNameKey(name),maximum=maxAmountForUnit(unit);
    const visits=[];
    for(const log of history){
      const entries=(Array.isArray(log.entries)?log.entries:[]).filter(e=>
        typeof e?.name==='string' && movementNameKey(e.name)===key && e.unit===unit &&
        Number.isInteger(Number(e.sets)) && e.sets>=1 && e.sets<=99 &&
        Number.isInteger(Number(e.amount)) && e.amount>=1 && e.amount<=maximum &&
        (unit!=='次'||e.kg==null||e.kg===''||Number.isFinite(Number(e.kg))&&e.kg>=0&&e.kg<=1000));
      if(entries.length)visits.push({log,entries,dose:doses(entries).values().next().value});
    }
    return visits;
  }

  function showMovementHistory(name,unit,visits,firstSet,onReuse) {
    let shown=0;
    openDialog(name+'历史',(visits.length>1?'<div id="history-trend"></div>':'')+
      '<div id="history-visits" class="vspace"></div><button type="button" id="history-more" class="button quiet compact">更早的训练</button>');
    const list=dialog.querySelector('#history-visits'), more=dialog.querySelector('#history-more');
    const trend=dialog.querySelector('#history-trend');
    if(trend)renderHistoryTrend(trend,visits,unit);
    function appendVisits(){
      const end=Math.min(shown+5,visits.length);
      for(;shown<end;shown++){
        const {log,entries,dose}=visits[shown];
        const date=Number.isFinite(Date.parse(log.finishedAt))?new Date(log.finishedAt).toLocaleString('zh-CN',{year:'numeric',month:'numeric',day:'numeric',hour:'2-digit',minute:'2-digit'}):log.date;
        list.insertAdjacentHTML('beforeend','<details class="history-visit"'+(shown===0?' open':'')+'><summary><strong>'+escape(date)+' · '+escape(log.name)+'</strong><small>'+escape(doseLabel(dose,unit))+'</small></summary>'+
          entries.map((e,i)=>'<div class="history-set"><span>'+escape(e.sets)+' 组 × '+escape(e.amount)+' '+escape(unit)+
            (unit==='次' && e.kg!=null && e.kg!==''?' · '+escape(e.kg)+' kg':'')+'</span>'+
            (onReuse?'<button type="button" class="button quiet compact" data-visit="'+shown+'" data-set="'+i+'">'+
              (firstSet?'记下这一组':'按此记录加一组')+'</button>':'')+'</div>').join('')+'</details>');
      }
      more.hidden=shown>=visits.length;
    }
    more.onclick=appendVisits;
    if(onReuse)list.onclick=event=>{
      const button=event.target.closest('button[data-visit]');
      if(button)onReuse(visits[Number(button.dataset.visit)].entries[Number(button.dataset.set)]);
    };
    appendVisits();
  }

  function renderHistoryTrend(region,visits,unit) {
    const recent=visits.slice(0,8).reverse();
    const amountLabel=unit==='次'?'总次数':'总时长（'+unit+'）';
    const canChooseLoad=unit==='次' && recent.some(visit=>visit.dose.loads.length);
    region.innerHTML='<section class="history-trend vspace"><div class="section-heading"><h3>最近 '+recent.length+' 次</h3>'+
      (canChooseLoad?'<label class="history-metric">统计项<select id="history-metric"><option value="amount">'+amountLabel+
        '</option><option value="load">单组最高负重</option></select></label>':'<small>'+amountLabel+'</small>')+
      '</div><p class="history-trend-latest" role="status"></p><ol class="history-bars" role="list"></ol></section>';
    const picker=region.querySelector('#history-metric'),bars=region.querySelector('.history-bars');
    bars.style.setProperty('--visit-count',recent.length);
    function draw(){
      const load=picker?.value==='load', suffix=load?'kg':unit;
      const values=recent.map(({dose})=>load?(dose.loads.length?Math.max(...dose.loads):null):dose.total);
      const max=Math.max(1,...values.filter(value=>value!=null)), latest=values.at(-1);
      const label=value=>value.toLocaleString('zh-CN',{maximumFractionDigits:2});
      region.querySelector('.history-trend-latest').textContent=latest==null?'最近一次未记重量':'最近一次 '+label(latest)+' '+suffix;
      bars.innerHTML=recent.map(({log},index)=>{
        const value=values[index], day=new Date(logTimestamp(log));
        const date=Number.isFinite(day.getTime())?(day.getMonth()+1)+'/'+day.getDate():log.date;
        const description=date+' · '+(value==null?'未记重量':label(value)+' '+suffix);
        const height=value==null?2:Math.max(3,value/max*100);
        return '<li aria-label="'+escape(description)+'" data-history-value="'+(value??'')+'"><span class="history-bar-slot" aria-hidden="true">'+
          '<span class="history-bar'+(value==null?' missing':'')+'" style="height:'+height+'%"></span></span>'+
          '<span aria-hidden="true" class="history-bar-value">'+(value==null?'—':escape(label(value)))+'</span>'+
          '<span aria-hidden="true" class="history-bar-date">'+escape(date)+'</span></li>';
      }).join('');
    }
    if(picker)picker.onchange=draw;
    draw();
  }

  function planProgress(target,actual) {
    const recorded=Math.min(target.sets,actual?.sets||0);
    let met=0,missingWeight=0,index=0,consumed=0,firstGap='',missingIndex=0;
    const groups=actual?.groups||[];
    let remaining=groups[0]?.sets||0;
    for(const plan of target.groups) {
      for(let wanted=plan.sets;wanted>0 && index<groups.length;){
        const group=groups[index],count=Math.min(wanted,remaining);
        const which='第 '+(consumed+1)+' 组';
        if(group.amount<plan.amount){
          firstGap ||= which+'记录了 '+group.amount+' '+target.unit+'，目标是 '+plan.amount+' '+target.unit+'。';
        } else if(target.unit!=='次'||!(plan.kg>0)||group.kg>=plan.kg)met+=count;
        else if(group.kg==null){missingWeight+=count;missingIndex ||= consumed+1;}
        else firstGap ||= which+'记录了 '+group.kg+' kg，目标是 '+plan.kg+' kg。';
        consumed+=count;
        wanted-=count;
        remaining-=count;
        if(remaining===0)remaining=groups[++index]?.sets||0;
      }
    }
    return {planned:target.sets,recorded,met,missingWeight,firstGap,missingIndex};
  }

  function progressLabel(p) {
    return [[p.met,'达标'],[p.recorded-p.met-p.missingWeight,'低于目标'],
      [p.missingWeight,'未填重量'],[p.planned-p.recorded,'没记']]
      .filter(([count])=>count>0).map(([count,label])=>count+' 组'+label).join(' · ');
  }

  function reviewFor(log,history) {
    const actual=doses(log.entries), targets=doses(log.planTargets);
    const keys=new Set([...targets.keys(),...actual.keys()]);
    const prior=new Map();
    for(const old of priorLogs(log,history)){
      if(prior.size===keys.size)break;
      for(const [key,dose] of doses(old.entries))
        if(keys.has(key) && !prior.has(key))prior.set(key,{dose,date:Number.isFinite(Date.parse(old.finishedAt))?dayKey(new Date(old.finishedAt)):old.date});
    }
    const rows=Array.from(keys,key=>{
      const done=actual.get(key),target=targets.get(key),entry=done||target;
      return {name:entry.name,unit:entry.unit,actual:done,target,prior:prior.get(key),progress:target?planProgress(target,done):null};
    });
    const progress={planned:0,recorded:0,met:0,missingWeight:0};
    for(const {progress:item} of rows){
      if(!item)continue;
      progress.planned+=item.planned;
      progress.recorded+=item.recorded;
      progress.met+=item.met;
      progress.missingWeight+=item.missingWeight;
    }
    const missed=rows.find(r=>r.progress && r.progress.met<r.progress.planned);
    const first=rows.find(r=>r.actual);
    let next='';
    if(missed){
      const outcome=missed.progress;
      if(!outcome.recorded)next=missed.name+(log.repeatFrom?'参考 ':'原定 ')+doseLabel(missed.target,missed.unit)+'，本次没有记组。';
      else if(outcome.missingWeight)next=missed.name+'第 '+outcome.missingIndex+' 组没填重量。还记得的话，可以在逐组记录里补上。';
      else if(outcome.firstGap)next=missed.name+outcome.firstGap;
      else next=missed.name+'记了 '+outcome.recorded+' 组，还有 '+(outcome.planned-outcome.recorded)+' 组没记。可以先核对记录。';
    }
    else if(first)next='下次练'+first.name+'时，可用本次的 '+doseLabel(first.actual,first.unit)+' 作对照。';
    return {rows,next,progress};
  }

  function unrecordedTargets(log) {
    if (!log.id || !Array.isArray(log.planTargets) || !log.planTargets.length) return null;
    const matches = new Map(availableMovements().map(move=>[movementNameKey(move.name),move]));
    const plan = [];
    for (const goal of log.planTargets) {
      if (typeof goal?.name !== 'string') return null;
      const move = matches.get(movementNameKey(goal.name));
      if (!move || move.unit !== goal.unit) return null;
      plan.push({...goal,name:move.name});
    }
    const targets = repeatTargets({entries:plan});
    if (!targets) return null;
    // One recorded set occupies one slot even if its load or amount was lower.
    // Keep separate targets for the same movement in their original order.
    const counts = new Map([...doses(log.entries)].map(([key,d])=>[key,d.sets]));
    const remaining = [];
    for (const target of targets) {
      const key = JSON.stringify([movementNameKey(target.name),target.unit]);
      const saved = counts.get(key)||0;
      const used = Math.min(target.sets,saved);
      counts.set(key,saved-used);
      if (target.sets>used) remaining.push({...target,sets:target.sets-used});
    }
    return remaining.length ? remaining : null;
  }

  function previewUnrecorded(log,example=false) {
    const targets = unrecordedTargets(log);
    if (!targets) { render();return; }
    const snapshot = item=>JSON.stringify([item.id,item.date,item.name,item.planTargets,item.entries]);
    const expected = snapshot(log);
    const details = targets.map(e=>'<li><b>'+escape(e.name)+'</b><span>'+e.sets+' 组 × '+e.amount+' '+escape(e.unit)+
      (e.kg!=null?' · '+e.kg+' kg':'')+'</span></li>').join('');
    const count=targets.reduce((sum,item)=>sum+Number(item.sets),0);
    openDialog('这几组还没记','<div class="remaining-preview"><p>已经练过了？先回报告核对一下。想改天练，可以只带上这几组。</p>'+
      '<ul>'+details+'</ul><p role="status"></p>'+
      (example?'<small>这是示例。查看自己的报告时，可以从这里单独开一场训练。</small>':current()?'<p>你还有一场训练没结束。先回首页接着练，结束后可以再来。</p>':
        '<button type="button" class="button primary" id="start-remaining">另开一场练这 '+count+' 组</button>'+
        '<small>从零开始记，原报告和排课不变。</small>')+'</div>');
    const start=dialog.querySelector('#start-remaining');
    if(!start)return;
    start.onclick=()=>{
      const status=dialog.querySelector('.remaining-preview [role=status]');
      if(!status||!dialog.open||page()!=='result'||selectedResult?.id!==log.id)return;
      let latest;
      try {latest=JSON.parse(localStorage.getItem(storageKey)||'{}').logs?.find(item=>item.id===log.id);}
      catch {status.textContent='暂时读不到原记录，请稍后再试。';return;}
      if(!latest || snapshot(latest)!==expected ||
         JSON.stringify(unrecordedTargets(latest))!==JSON.stringify(targets) || current()){
        status.textContent='记录刚刚变了，请关闭后重新核对。';
        start.disabled=true;return;
      }
      const entries=targets.map((target,targetIndex)=>({...target,targetIndex,sets:'0',kg:target.kg??''}));
      const title=String(log.name||'训练').trim();
      const name=title.endsWith(' · 未记组') ? title : title+' · 未记组';
      if(saveNewDraft(name,entries,{withinPlan:false,planTargets:targets,
          repeatFrom:{id:log.id,date:log.date,unrecorded:true}})) dialog.close();
      else {status.textContent='已有训练进度，已保留原记录。';start.disabled=true;}
    };
  }

  function spanText(log) {
    const start=Date.parse(log.startedAt),finish=Date.parse(log.finishedAt),seconds=(finish-start)/1000;
    if(!Number.isFinite(seconds)||seconds<=0)return '';
    if(seconds>=86400)return '跨日记录，'+dayKey(new Date(finish))+' 结束';
    const cross=dayKey(new Date(start))!==dayKey(new Date(finish));
    const at=ms=>new Date(ms).toLocaleTimeString('zh-CN',{hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
    const length=seconds<60?'不到 1 分钟':timeLabel(Math.floor(seconds/60)*60).replace(/分$/,'分钟');
    return at(start)+' – '+(cross?'次日 ':'')+at(finish)+' · '+length+'（含中途休息）';
  }

  function timeLabel(seconds) {
    return [[Math.floor(seconds/3600),'小时'],[Math.floor(seconds/60)%60,'分'],[seconds%60,'秒']]
      .filter(([n])=>n>0).map(([n,unit])=>n+' '+unit).join(' ');
  }

  function compareDose(row) {
    const now=row.actual,old=row.prior?.dose;
    if(!now||!old)return '';
    const change=now.sets-old.sets;
    if(change)return '比上次'+(change>0?'多':'少')+'记了 '+Math.abs(change)+' 组';
    const both='同为 '+now.sets+' 组 · ';
    let note='';
    if(row.unit==='次'){
      if(!now.loads.length&&!old.loads.length)note=' · 两次都未填重量';
      else if(now.partial||old.partial)return both+'重量记录不全，暂不比较次数';
      else if(new Set(now.loads).size>1||new Set(old.loads).size>1)return both+'有不同重量的组，建议逐组对照';
      else if(now.loads[0]!==old.loads[0])return both+'两次负重不同，暂不比较次数';
    }
    const delta=now.total-old.total;
    return both+(delta?'比上次'+(delta>0?'多':'少')+' '+Math.abs(delta):'与上次一样，共 '+now.total)+' '+row.unit+note;
  }

  function outcomePanel(log,p) {
    if(!p.planned)return '';
    const missing=p.planned-p.recorded;
    const parts=[['达到目标',p.met,'met'],['未达目标',p.recorded-p.met-p.missingWeight,'short'],
      ['缺重量',p.missingWeight,'unclear'],['未记',missing,'missing']].filter(part=>part[1]>0);
    const bars=parts.map(([,value,color])=>'<i class="'+color+'" style="flex:'+value+'"></i>').join('');
    const legend=parts.map(([name,value,color])=>'<span class="'+color+'">'+name+' '+value+' 组</span>').join('');
    return '<section class="outcome-card"><div class="outcome-title"><h2>'+(log.repeatFrom?'对照参考记录':'对照开练时的计划')+
      '</h2><span>已记 '+p.recorded+' / '+p.planned+' 组</span></div><div aria-hidden="true" class="outcome-line">'+bars+
      '</div><div class="outcome-legend">'+legend+'</div>'+
      (missing&&unrecordedTargets(log)?button('看看没记的 '+missing+' 组','preview-remaining','quiet compact'):'')+'</section>';
  }

  function reportOrigin(value){
    return ['profile','train','today','week-review'].includes(value)?value:'today';
  }

  // Demo data is never merged into the user's state. Its route ignores all
  // private log IDs, movement history, corrections, drafts and video stores.
  const sampleURL='#result?example=upper';
  function sampleReport() {
    const bench=(sets,amount)=>({name:'杠铃卧推',unit:'次',sets,amount,kg:40});
    const row=(sets,kg)=>({name:'坐姿绳索划船',unit:'次',sets,amount:10,kg});
    const hold={name:'平板支撑',unit:'秒',sets:1,amount:40};
    const entries=[bench(1,8),bench(1,7),row(1,null),hold];
    const date='2026-12-15';
    return {
      log:{id:'example-upper',name:'上肢力量',date,entries,...workoutTotals(entries),
        startedAt:date+'T18:24:00',finishedAt:date+'T19:06:00',
        planTargets:[bench(3,8),row(2,35),hold]},
      history:[{date:'2026-12-12',entries:[bench(1,7),bench(1,6)]}]
    };
  }

  function result() {
    if(location.hash===sampleURL) {
      selectedResult=null;
      const demo=sampleReport();
      return renderReport(demo.log,demo.history,returnLink('today','返回今天'),true);
    }
    const hasTarget=location.hash.startsWith('#result?');
    if(hasTarget){
      const params=new URLSearchParams(location.hash.slice('#result?'.length));
      const id=params.get('log');
      selectedResult=id?data.logs.find(log=>log.id===id):null;
      resultReturn=reportOrigin(params.get('from'));
    }else{
      const stored=history.state?.fitnessReport || legacyResult || read(resultKey);
      const saved=stored?.log;
      selectedResult=saved ? data.logs.find(item=>saved.id ? item.id===saved.id :
        !item.id && JSON.stringify(item)===JSON.stringify(saved)) : data.logs[0];
      resultReturn=reportOrigin(stored?.back);
      if(selectedResult && !history.state?.fitnessReport){
        try{history.replaceState({...history.state,fitnessReport:{log:selectedResult,back:resultReturn}},'');}catch{}
      }
    }
    const back=returnLink(resultReturn,{profile:'返回我的',train:'返回训练',today:'返回今天','week-review':'返回每周复盘'}[resultReturn]);
    if (!selectedResult) return '<section class="app-page">'+back+head(hasTarget||data.logs.length?'本机找不到这次训练':'还没有训练报告')+
      '<a class="button quiet" href="#profile">查看训练记录</a></section>';
    return renderReport(selectedResult,data.logs,back,false);
  }

  function renderReport(log,records,back,example) {
    const stat=(n,label)=>'<div class="stat'+(String(n).length>5?' long':'')+'"><b>'+escape(n)+'</b><small>'+label+'</small></div>';
    const entries=Array.isArray(log.entries)?log.entries:[];
    const review=reviewFor(log,records);
    const rows=review.rows.map(row=>'<div class="result-entry"><strong>'+escape(row.name)+'</strong>'+
      (row.target?'<p>'+(log.repeatFrom?'参考 · ':'计划 · ')+escape(doseLabel(row.target,row.unit))+'</p>':'')+
      '<p>本次 · '+escape(doseLabel(row.actual,row.unit))+'</p>'+
      (row.progress?'<p class="muted">'+escape(progressLabel(row.progress))+'</p>':'')+
      (row.prior?'<p class="muted">上次（'+escape(row.prior.date)+'） · '+escape(doseLabel(row.prior.dose,row.unit))+'</p>':'')+
      (row.prior&&row.actual?'<p class="comparison">'+escape(compareDose(row))+'</p>':'')+
      (example || (log.id && data.logs.includes(log))?resultSets(row,example):'')+
      (row.actual&&!example&&ClipCount.check(row.name)&&!entries.some(e=>e.name===row.name&&ClipCount.savedReview(e))?
        '<details class="coach-details"><summary>下次练这个动作怎么自查</summary><p>'+escape(ClipCount.check(row.name))+'</p></details>':'')+
      (row.actual&&!example?button('动作历史','history-from-report','quiet compact','data-history-name="'+escape(row.name)+
        '" data-history-unit="'+escape(row.unit)+'" aria-label="查看'+escape(row.name)+'动作历史"'):'')+'</div>').join('');
    const measured=entries.filter(e=>e?.unit==='次'&&Number(e.kg)>0);
    const volume=measured.reduce((sum,e)=>sum+e.sets*e.amount*e.kg,0);
    const timed=Number(log.seconds||0)+60*Number(log.minutes||0);
    const span=spanText(log);
    const source=[];
    const videoSets=entries.filter(e=>e?.videoClipID).reduce((sum,e)=>sum+Number(e.sets),0);
    if(volume)source.push('容量只算了有负重的 '+measured.reduce((n,e)=>n+Number(e.sets),0)+' 组');
    if(videoSets)source.push(videoSets+' 组经录像核对');
    if(log.capturedClips)source.push('录制 '+Number(log.capturedClips)+' 段');
    const figures=(log.sets?stat(log.sets,'已记组数'):'')+(log.total?stat(log.total,'总次数'):'')+
      (timed>0?stat(timeLabel(timed),'计时动作'):'')+
      (volume?stat(volume.toLocaleString('zh-CN',{maximumFractionDigits:2}),'容量 kg'):'');
    const help=figures?(source.join(' · ')||'根据手动记录汇总'):
      (log.capturedClips?'留了 '+Number(log.capturedClips)+' 段录像，还没记组。核对后可以把次数记进这份报告。':'这次没有记组。');
    const action=example?'<span class="sample-badge">示例 · 不计入记录</span>':
      log.id && data.logs.includes(log) && repeatTargets(log)?button('按这次再练','repeat-workout','quiet compact'):'';
    return '<section class="app-page result-page">'+back+head('训练报告','',action)+
      '<article class="panel vspace report-totals"><time>'+escape(log.date)+'</time><h2>'+escape(log.name)+
      '<svg class="finished-mark" viewBox="0 0 61 49" fill="none" aria-hidden="true"><path d="M47 8C31-2 11 9 7 22c-4 17 14 26 29 21 12-4 18-18 15-26M18 24l9 9C34 21 44 13 56 5" stroke="currentColor" stroke-width="3.6" stroke-linecap="round" stroke-linejoin="round"/></svg></h2>'+
      (span?'<p class="record-span">'+escape(span)+'</p>':'')+
      (figures?'<div class="stats">'+figures+'</div>':'')+'<p class="recap-source">'+escape(help)+'</p></article>'+
      (example?'':'<div id="workout-clip">'+clipLink(log.id)+'</div>')+outcomePanel(log,review.progress)+
      (review.next?'<section class="recap-note"><h2><svg viewBox="0 0 24 24" aria-hidden="true"><path d="m3 16 12-12q2-2 4 0t0 4L7 20l-5 1 1-5Zm1 0 3 3m4 2 10-1"/></svg>练后提示</h2><p>'+escape(review.next)+'</p></section>':'')+
      workoutJournal(log,example)+
      '<section class="panel section-gap vspace"><h2>动作明细</h2>'+(rows||'<p>'+escape(log.exercise)+'</p>')+'</section>'+
      '</section>';
  }

  function resultSets(row,readOnly) {
    if(!row.actual?.groups.length)return '';
    let first=1;
    const groups=row.actual.groups.map(group=>{
      const last=first+group.sets-1, label='第 '+(first===last?first:first+'–'+last)+' 组';
      const detail=group.amount+' '+row.unit+(group.kg!=null && row.unit==='次'?' · '+group.kg+' kg':'')+(group.videoClipID?' · 录像核对':'');
      const contents='<div class="history-set"><span>'+escape(label)+' · '+escape(detail)+'</span>'+
        (readOnly?'':'<button type="button" class="button quiet compact" data-correct-result-set="'+group.index+'">更正一组</button>')+'</div>';
      first=last+1;
      return contents;
    }).join('');
    return '<details class="history-visit"><summary>逐组记录</summary>'+groups+'</details>';
  }

  function correctionForm(log,index,submit) {
    const entry=log.entries?.[index];
    if(!entry || !['次','秒','分钟'].includes(entry.unit) || !log.id)return;
    const limit=maxAmountForUnit(entry.unit),number=Number(entry.sets),reps=entry.unit==='次';
    const first=log.entries.slice(0,index).filter(e=>e?.unit===entry.unit && typeof e.name==='string' &&
      movementNameKey(e.name)===movementNameKey(entry.name)).reduce((sum,e)=>sum+Number(e.sets),1);
    const last=first+number-1;
    const selection=number>1?'<label>要更正的组（第 '+first+'–'+last+' 组）'+
      '<input name="position" type="number" inputmode="numeric" min="'+first+'" max="'+last+'" step="1" value="'+first+'" required></label>':'';
    openDialog('更正记组','<form id="correct-result-set" class="form"><strong>'+escape(entry.name)+'</strong>'+
      selection+'<label>'+(reps?'次数':'时长（'+entry.unit+'）')+
      '<input name="amount" type="number" inputmode="numeric" min="1" max="'+limit+'" step="1" required value="'+escape(entry.amount)+'"></label>'+
      (reps?'<label>本组重量（kg，选填）<input name="kg" type="number" inputmode="decimal" min="0" max="1000" step="any" value="'+
        escape(entry.kg??'')+'"></label>':'')+'<small role="status"></small><button type="submit" class="button primary">保存更正</button></form>');
    const form=dialog.querySelector('#correct-result-set'),notice=form.querySelector('[role=status]');
    form.onsubmit=event=>{
      event.preventDefault();
      if(!form.reportValidity())return;
      const offset=Number(form.elements.position?.value??first)-first,amount=Number(form.elements.amount.value);
      if(!Number.isInteger(offset)||offset<0||offset>=number||!Number.isInteger(amount)||amount<1||amount>limit)return;
      const value=form.elements.kg?.value;
      const kg=reps && value!==''?Number(value):null;
      if(kg!==null && (!Number.isFinite(kg)||kg<0||kg>1000))return;
      const corrected={...entry,sets:1,amount,kg};
      if(Number(entry.amount)!==amount || !ClipCount.savedReview(entry))delete corrected.motionReview;
      const groups=[
        ...(offset>0?[{...entry,sets:offset}]:[]),
        corrected,
        ...(number-offset>1?[{...entry,sets:number-offset-1}]:[])
      ];
      submit(groups,notice);
    };
  }

  function editRecordedSets(name){
    const unit=unitFor(name),source=draft,snapshot=draftSnapshot;
    const entries=source.entries.map(e=>({...e,unit:unitFor(e.name)}));
    let count=0;
    const rows=entries.map((entry,i)=>{
      if(entry.name!==name || !(Number(entry.sets)>0))return '';
      const first=count+1;
      count+=Number(entry.sets);
      const label='第 '+(first===count?first:first+'–'+count)+' 组';
      return '<div class="history-set"><span>'+label+' · '+escape(entry.amount)+' '+unit+
        (unit==='次' && entry.kg!=null && entry.kg!==''?' · '+escape(entry.kg)+' kg':'')+'</span>'+
        '<button type="button" class="button quiet compact" data-correct-active="'+i+'">更正一组</button></div>';
    }).join('');
    openDialog(name+' · 已记 '+count+' 组','<div class="vspace">'+rows+'</div>');
    const matches=()=>current()===source && draftSnapshot===snapshot;
    for(const control of dialog.querySelectorAll('[data-correct-active]'))control.onclick=()=>{
      if(!matches()){dialog.close();alertText('训练已更新，请重新选择。');return;}
      const index=Number(control.dataset.correctActive);
      correctionForm({id:source.id,entries},index,(groups,notice)=>{
        if(!matches()){notice.textContent='训练已更新，请关闭后重新选择。';return;}
        // Keep the user's unsaved next set on just one batch after a split.
        const pending=source.entries[index].pendingSet;
        const parts=groups.map(g=>{
          const part={...g,sets:String(g.sets),amount:String(g.amount),kg:g.kg==null?'':String(g.kg),untouched:false};
          delete part.pendingSet;
          return part;
        });
        if(pending)parts.at(-1).pendingSet=pending;
        const next={...source,entries:[...source.entries]};
        next.entries.splice(index,1,...parts);
        const shift=parts.length-1;
        if(next.selected>=index)next.selected+=shift;
        if(next.lastSet?.index>=index){
          const last=next.lastSet;
          next.lastSet={...last,index:last.index+shift,created:last.created || (last.index===index && shift>0)};
        }
        if(!save(draftKey,next)){dialog.close();return;}
        draft=next;
        dialog.close();render();alertText('已更正这一组');
      });
    };
  }

  function openSetCorrection(log,index) {
    correctionForm(log,index,(groups,notice)=>{
      try {data={...defaults,...JSON.parse(localStorage.getItem(storageKey)||'{}')};}
      catch {notice.textContent='暂时无法读取本机训练记录。';return;}
      const latest=data.logs.find(item=>item.id===log.id);
      if(!latest||JSON.stringify(latest.entries)!==JSON.stringify(log.entries)){
        notice.textContent='这条训练记录已更新，请关闭后重新选择要更正的组。';
        return;
      }
      const entries=[...latest.entries.slice(0,index),...groups,...latest.entries.slice(index+1)];
      const updated={...latest,...workoutTotals(entries),entries};
      if(!persist({...data,logs:data.logs.map(item=>item.id===updated.id?updated:item)}))return;
      selectedResult=updated;
      dialog.close();
      alertText('已保存更正');
    });
    onDialogClose(dialog.firstElementChild,()=>{if(!dialog.open && page()==='result')render();});
  }

  document.addEventListener('click',event=>{
    const trigger=event.target.closest('[data-correct-result-set],[data-action=repeat-workout],[data-action=preview-remaining],[data-action=write-workout-note],[data-action=history-from-report]');
    if(!trigger || page()!=='result')return;
    if(location.hash===sampleURL){
      if(trigger.dataset.action==='preview-remaining')previewUnrecorded(sampleReport().log,true);
      return;
    }
    if(trigger.dataset.action==='history-from-report'){
      const {historyName:name,historyUnit:unit}=trigger.dataset;
      showMovementHistory(name,unit,movementHistory(name,unit,null));
      return;
    }
    const log=data.logs.find(item=>selectedResult?.id===item.id);
    if(!log)return;
    if(trigger.dataset.action==='repeat-workout')repeatWorkout(log);
    else if(trigger.dataset.action==='write-workout-note')editWorkoutNote(log,data.posts.find(p=>p.workoutID===log.id));
    else if(trigger.dataset.action==='preview-remaining')previewUnrecorded(log);
    else openSetCorrection(log,Number(trigger.dataset.correctResultSet));
  });

  // The association lives on the confirmed set. Reopening a video edits that
  // same set, and deleting a video never removes the user's training history.
  // Markers are a local playback aid. They never silently replace a confirmed count.
  // Playback bounds are offsets in the original movie. Never cut or replace the blob.
  function reviewWindow(video,bar,old,clock,changed){
    const panel=document.createElement('details');
    panel.className='review-window';
    panel.innerHTML='<summary>选段回看</summary><div class="range-track" aria-hidden="true"><i></i></div>'+
      '<div class="range-fields"><button type="button" data-at="start">设为起点</button>'+
      '<button type="button" data-at="end">设为终点</button><button type="button" data-reset>恢复整段</button></div>'+
      '<small role="status"></small>';
    const summary=panel.querySelector('summary'),note=panel.querySelector('small');
    const track=panel.querySelector('i'),reset=panel.querySelector('[data-reset]');
    const repeat=document.createElement('button');
    repeat.type='button';repeat.className='range-play';repeat.textContent='循环回看';
    repeat.setAttribute('aria-pressed','false');
    bar.prepend(repeat,panel);
    const saved=old?.reviewRangeMs;
    let bounds=Array.isArray(saved)&&saved.length===2&&saved.every(Number.isSafeInteger)&&
      saved[0]>=0&&saved[1]-saved[0]>=500?saved.slice():null;
    let total=0,looping=false,frame=0;
    const inside=ms=>!bounds||(ms>=bounds[0] && ms<=bounds[1]);
    function draw(){
      const start=bounds?.[0]??0,end=bounds?.[1]??total;
      summary.textContent=bounds?clock(start)+' – '+clock(end):'选段回看';
      track.style.marginLeft=(total?100*start/total:0)+'%';
      track.style.width=(total?100*(end-start)/total:100)+'%';
      reset.disabled=!bounds;
      repeat.hidden=!bounds;
      repeat.disabled=!total;
      for(const button of panel.querySelectorAll('[data-at]'))button.disabled=!total;
      note.textContent=total?'暂停到目标画面再设起止点。保存这组时保留选段和原片。':'读取时长后可选段，未知时长仍可逐次标记。';
    }
    function stop(){
      looping=false;cancelAnimationFrame(frame);
      repeat.textContent='循环回看';repeat.setAttribute('aria-pressed','false');
    }
    function ready(){
      const ms=Math.round(video.duration*1000);
      total=Number.isSafeInteger(ms)&&ms>=500&&!video.error?ms:0;
      if(total&&bounds&&bounds[1]>total){stop();bounds=null;queueMicrotask(changed);}
      draw();
    }
    function playback(){
      video.play().catch(()=>{stop();note.textContent='请先用播放器播放，再尝试循环回看。';});
    }
    function follow(){
      if(!looping||!bounds||!dialog.open||!video.isConnected){stop();return;}
      if(!video.seeking){
        const ms=video.currentTime*1000;
        if(ms>=bounds[1]||ms<bounds[0]-5){
          video.currentTime=bounds[0]/1000;
          if(video.paused)playback();
        }
      }
      frame=requestAnimationFrame(follow);
    }
    repeat.onclick=()=>{
      if(looping){stop();video.pause();return;}
      if(!bounds||!total)return;
      looping=true;repeat.textContent='停止循环';repeat.setAttribute('aria-pressed','true');
      video.currentTime=bounds[0]/1000;
      playback();follow();
    };
    video.addEventListener('pause',()=>{if(!video.ended)stop();});
    video.addEventListener('error',stop);
    onDialogClose(video,stop);
    for(const event of ['loadedmetadata','durationchange','error'])video.addEventListener(event,ready);
    for(const button of panel.querySelectorAll('[data-at]'))button.onclick=()=>{
      if(!total||video.seeking){note.textContent='请等画面停稳后再设置。';return;}
      stop();video.pause();
      const next=bounds?bounds.slice():[0,total];
      next[button.dataset.at==='start'?0:1]=Math.round(video.currentTime*1000);
      if(next.some(ms=>!Number.isSafeInteger(ms)||ms<0||ms>total)){note.textContent='请换到录像范围内的画面再设置。';return;}
      if(next[1]-next[0]<500){note.textContent='终点应比起点至少晚 0.5 秒，调整画面后再试。';return;}
      bounds=next[0]===0&&next[1]===total?null:next;
      draw();changed();
    };
    reset.onclick=()=>{stop();video.pause();bounds=null;draw();changed();};
    ready();
    return {inside,read:()=>bounds?.slice()??null,stop};
  }

  // Track only in-memory results from a verified opening. Changing the
  // person, range, marks or count must not seed the next automatic offer.
  const directReviews=new WeakSet();
  function returnMarkers(video,form,old,row,repeatLoad){
    const marks=(Array.isArray(old?.returnMarksMs)?old.returnMarksMs:[])
      .filter(v=>Number.isSafeInteger(v)&&v>=0).slice(0,999);
    const bar=document.createElement('section');
    bar.className='return-markers';
    bar.innerHTML='<div class="marker-actions"><button type="button" id="add-mark">标一次回位</button>'+
      '<button type="button" id="use-marks" disabled>按标记填次数</button></div>'+
      '<div class="marker-list" aria-label="回位时间点"></div><small role="status"></small>';
    form.before(bar);
    const add=bar.querySelector('#add-mark'),use=bar.querySelector('#use-marks');
    const list=bar.querySelector('.marker-list'),hint=bar.querySelector('[role=status]');
    function clock(ms){
      const seconds=Math.floor(ms/1000);
      return Math.floor(seconds/60)+':'+String(seconds%60).padStart(2,'0')+'.'+String(Math.floor(ms%1000/10)).padStart(2,'0');
    }
    let assist,analysis=ClipCount.savedReview(old)??null;
    const range=reviewWindow(video,bar,old,clock,()=>{draw();assist?.reset();});
    const included=()=>marks.filter(range.inside);
    function ready(){add.disabled=video.readyState<2 || video.seeking || !!video.error || marks.length>=999;}
    for(const event of ['loadeddata','seeking','seeked','canplay','error'])video.addEventListener(event,ready);
    function draw(){
      ready();marks.sort((a,b)=>a-b);
      const count=included().length;
      use.disabled=!count;
      use.textContent=count?'填入 '+count+' 次':'按标记填次数';
      hint.textContent=marks.length?'点时间回看。保存这组后，标记会留在本机。':'每次动作回位时点一下，也可以直接填写次数。';
      if(range.read())hint.textContent='选段内 '+count+' 次 · 段外 '+(marks.length-count)+' 次。只填入段内标记，原标记全部保留。';
      list.replaceChildren();
      marks.forEach((ms,i)=>{
        const sample=document.createElement('div');
        const seek=document.createElement('button'),remove=document.createElement('button');
        seek.type=remove.type='button';
        seek.textContent=(i+1)+' · '+clock(ms);
        seek.setAttribute('aria-label','回看第 '+(i+1)+' 个标记，'+clock(ms));
        if(!range.inside(ms)){
          sample.className='outside-range';
          seek.setAttribute('aria-label',seek.getAttribute('aria-label')+'，选段外');
        }
        seek.onclick=()=>{range.stop();video.pause();video.currentTime=ms/1000;};
        remove.textContent='×';remove.setAttribute('aria-label','删除第 '+(i+1)+' 个标记');
        remove.onclick=()=>{
          marks.splice(i,1);draw();
          hint.textContent='已移除标记，核对次数未自动更改。';
        };
        sample.append(seek,remove);list.append(sample);
      });
    }
    add.onclick=()=>{
      const ms=Math.round(video.currentTime*1000);
      if(!Number.isSafeInteger(ms)||ms<0||video.seeking)return;
      if(marks.includes(ms)){hint.textContent='这个时间点已标过，请继续播放。';return;}
      marks.push(ms);draw();
      const chip=list.children[marks.indexOf(ms)];
      list.scrollTop=chip.offsetTop+chip.offsetHeight-list.clientHeight;
    };
    use.onclick=()=>{
      const count=included().length;
      if(!count)return;
      form.elements.reps.value=String(count);
      form.elements.reps.dispatchEvent(new Event('input'));
      hint.textContent='已填入 '+count+' 次。核对动作和组别后保存。';
    };
    const canReplace=()=>old?.videoClipID===row.id && !!row.id && !analysis &&
      !old.reviewRangeMs && !range.read() && form.elements.movement.value===old.name &&
      marks.length>0 && JSON.stringify(marks)===JSON.stringify(old.returnMarksMs);
    assist=ClipCount.mount({video,form,bar,range,clock,row,repeatLoad,hasMarks:()=>included().length>0,canReplace,
      apply:(review,replace,direct)=>{
        if(replace){
          if(!canReplace() || review.range || review.cycles.length>999)return false;
          marks.length=0;
        }else if(included().length || marks.length+review.cycles.length>999)return false;
        if(direct && !review.range)directReviews.add(review);
        analysis=review;
        marks.push(...review.cycles.map(c=>c.end));draw();use.click();
        hint.textContent='点时间回看。删标记不会改动已填次数。';
        return true;
      }});
    draw();
    return ()=>{
      const saved={returnMarksMs:marks.slice(),reviewRangeMs:range.read()};
      if(ClipCount.valid(analysis,form.elements.movement.value,included(),Number(form.elements.reps.value),range.read()))
        saved.motionReview=analysis;
      else if(old?.motionReview)saved.motionReview=null;
      return saved;
    };
  }

  // Keep each confirmed recording on its own row. Manual batches may
  // contain many sets, but a link must always describe exactly one set.
  function captureFields(entry) {
    if(!entry.videoClipID || Number(entry.sets)!==1)return {};
    const {videoClipID,returnMarksMs,reviewRangeMs}=entry;
    return {videoClipID,returnMarksMs,reviewRangeMs,motionReview:ClipCount.savedReview(entry)};
  }

  // Read the linked row again at record time. Correcting, removing or
  // replacing a set must also remove its old advice from the next take.
  function reviewedSet(owner,name,id){
    if(!id || !acceptsRecording(owner))return;
    const entries=current().entries;
    const matches=entries.filter(e=>e.videoClipID===id);
    if(matches.length!==1 || Number(matches[0].sets)!==1 || matches[0].name!==name)return;
    const latest=entries.slice().reverse().find(e=>e.name===name && Number(e.sets)>0);
    if(matches[0]===latest)return latest;
  }

  async function reviewTake(clip,live,onSaved,previous=null) {
    const source=current(),snapshot=draftSnapshot;
    if(!source || !live() || source.id!==clip.owner || !clip.id || clip.source ||
       source.entries.some(e=>e.videoClipID===clip.id))return;
    const unchanged=()=>live() && current()===source && snapshot===draftSnapshot;
    const entries=source.entries.map(e=>({...e,sets:Number(e.sets),amount:Number(e.amount),
      kg:e.kg==null || e.kg===''?null:Number(e.kg),unit:unitFor(e.name)}));
    // Do not create a new training log. Confirm and link into the active
    // draft in one durable write, leaving previous sets and rest untouched.
    function commit(entry,selected,notice) {
      if(!unchanged() || entry.videoClipID!==clip.id || !valid(entry) ||
         localStorage.getItem(draftKey)!==snapshot ||
         JSON.parse(localStorage.getItem(storageKey)||'{}').logs?.some(log=>log.id===source.id)){
        notice.textContent='训练或机位已变化，未记组。请返回本次训练核对。';
        return;
      }
      const next={...source,entries:[...source.entries]};
      const index=selected?.index??source.selected;
      const prior=source.entries[index];
      const same=entry.name===prior.name;
      const saved={...entry,sets:'1',amount:String(entry.amount),kg:entry.kg==null?'':String(entry.kg),untouched:false};
      if(same && prior.targetIndex!=null)saved.targetIndex=prior.targetIndex;
      if(selected){
        const {offset}=selected;
        const rest=Number(prior.sets)-offset-1;
        const manual={...prior};
        delete manual.pendingSet;
        const parts=[...(offset?[{...manual,sets:String(offset)}]:[]),saved,
          ...(rest?[{...manual,sets:String(rest)}]:[])];
        if(prior.pendingSet)parts.at(-1).pendingSet=prior.pendingSet;
        next.entries.splice(index,1,...parts);
        if(next.selected>=index)next.selected+=parts.length-1;
      }else if(same && Number(prior.sets)===0){
        next.entries[index]=saved;
      }else{
        if(same && prior.pendingSet){
          next.entries[index]={...prior};
          delete next.entries[index].pendingSet;
        }
        next.entries.push(saved);
        if(same)next.selected=next.entries.length-1;
      }
      // An earlier manual "undo" must not remove a newly linked set.
      delete next.lastSet;
      const raw=JSON.stringify(next);
      try{localStorage.setItem(draftKey,raw);}
      catch{notice.textContent='本机空间不足，未记组。请腾出空间后再试。';return;}
      draft=next;draftSnapshot=raw;temporaryOnly=false;saveSession(draftKey,null);
      dialog.close();onSaved(entry.amount,entry.kg,entry.name,directReviews.has(entry.motionReview));
      alertText('已记 '+entry.amount+' 次，可以继续拍下一组');
    }
    const active=source.entries[source.selected];
    const pending=active.pendingSet && {name:active.name,...active.pendingSet};
    // Only an explicitly saved, adjacent camera set can suggest a load.
    // Read the actual recorded row, never a plan, pending set or model output.
    const priorWeight=()=>{
      if(!previous || !unchanged() || !clip.verified || !previous.lock || previous.owner!==source.id ||
         TrainingPhoto.lockFor(source.id)!==previous.lock || previous.id===clip.id || pending ||
         !['杠铃背蹲','高位下拉'].includes(previous.name) || active.name!==previous.name ||
         active!==reviewedSet(source.id,previous.name,previous.id))return null;
      try{if(localStorage.getItem(draftKey)!==snapshot)return null;}catch{return null;}
      const kg=Number(active.kg);
      return kg>0 && kg<=1000 && Math.round(kg*100)/100===kg ? kg : null;
    };
    let repeatLoad=null;
    if(priorWeight()!==null && await FitnessClips.belongsTo(previous.id,source.id)){
      repeatLoad={name:previous.name,read:priorWeight,priorID:previous.id};
    }
    if(!unchanged())return;
    const review=videoReview({id:source.id,entries},commit,pending,repeatLoad);
    return FitnessClips.reviewTake(clip,review,unchanged);
  }

  function videoReview(log,commitDraft=null,pending=null,repeatLoad=null) {
    const entries=Array.isArray(log.entries)?log.entries:[];
    const linked=id=>entries.find(e=>e.videoClipID===id);
    function open(row,video,order) {
      const old=linked(row.id);
      const known=availableMovements().filter(m=>m.unit==='次').map(m=>m.name);
      const recent=[...new Set(entries.filter(e=>e.unit==='次'&&known.includes(e.name)).map(e=>e.name))];
      const movements=[...recent,...known.filter(name=>!recent.includes(name))];
      const initial=old?.name || (movements.includes(row.label)?row.label:'');
      if(old && !movements.includes(initial))movements.push(initial);
      const optionsFor=names=>names.map(name=>'<option '+(initial===name?'selected':'')+'>'+escape(name)+'</option>').join('');
      const form=document.createElement('form');
      form.className='form clip-verification';
      form.innerHTML='<label>核对动作<select name="movement" required><option value="">选择按次数记录的动作</option>'+
        (recent.length?'<optgroup label="本次已练">'+optionsFor(recent)+'</optgroup>':'')+
        '<optgroup label="动作库">'+optionsFor(movements.slice(recent.length))+'</optgroup></select></label>'+
        '<label>计入方式<select name="target" required></select></label>'+
        '<div class="two"><label>核对次数<input name="reps" type="number" min="1" max="999" step="1" inputmode="numeric" required></label>'+
        '<label>重量（kg，选填）<input name="kg" type="number" min="0" max="1000" step="any" inputmode="decimal"></label></div>'+
        '<small role="status"></small><button class="button primary" type="submit">'+(old?'更新已关联的一组':'保存并计入训练')+'</button>';
      video.style.maxHeight='32vh';
      dialog.append(form);
      const {movement,target,reps,kg}=form.elements;
      const readMarks=returnMarkers(video,form,old,row,repeatLoad);
      const submit=form.querySelector('[type=submit]'), notice=form.querySelector('[role=status]');
      // Carry only a clip ID into the following dialog. Never transfer
      // marks, identity, weight or an automatic save between clips.
      const position=order.indexOf(row.id);
      const following=old?null:order.slice(position+1).concat(order.slice(0,position)).find(id=>!linked(id));
      const onward=document.createElement('input');
      if(following){
        onward.type='checkbox';onward.id='review-next';
        const label=document.createElement('label');
        label.className='review-next';
        label.append(onward,'保存后继续核对第 '+(order.indexOf(following)+1)+' 段');
        submit.before(label);
      }
      const options=new Map();
      let countEdited=false;
      reps.oninput=()=>{countEdited=reps.value!=='';};
      function fill(){
        const selected=options.get(target.value);
        const next=target.value==='new' && movement.value===pending?.name?pending:null;
        if(!countEdited)reps.value=selected?.entry.amount??next?.amount??'';
        kg.value=selected?.entry.kg??next?.kg??'';
        if(pending)notice.textContent=next?'保存后，这段录像会记为刚才填写的那一组。':'';
      }
      function refresh(){
        options.clear();target.replaceChildren();notice.textContent='';
        let order=0;
        entries.forEach((entry,index)=>{
          if(entry.unit!=='次'||movementNameKey(entry.name)!==movementNameKey(movement.value)||
             !Number.isInteger(entry.sets)||entry.sets<1||entry.sets>99)return;
          for(let offset=0;offset<entry.sets;offset++){
            order++;
            if(old?entry!==old:entry.videoClipID)continue;
            const key=index+'/'+offset;
            options.set(key,{entry,index,offset});
            target.add(new Option((old?'更新':'更正')+'第 '+order+' 组 · '+entry.amount+' 次',key));
          }
        });
        if(!old){
          if(options.size>0)target.prepend(new Option('选择已记的一组或新增',''));
          target.add(new Option(pending?.name===movement.value?'记下待确认的一组':'新增一组','new'));
          target.selectedIndex=0;
        }
        movement.disabled=target.disabled=!!old;
        fill();
      }
      refresh();movement.onchange=refresh;target.onchange=fill;
      form.onsubmit=async event=>{
        event.preventDefault();
        if(submit.disabled || !form.reportValidity())return;
        const name=movement.value, key=target.value, amount=Number(reps.value);
        const reviewData=readMarks();
        const weight=kg.value===''?null:Number(kg.value);
        const selected=options.get(key);
        if(!movements.includes(name)||(!selected && (old||key!=='new')) ||
           !Number.isInteger(amount)||amount<1||amount>999 ||
           (weight!==null && (!Number.isFinite(weight)||weight<0||weight>1000)))return;
        submit.disabled=true;
        try{
          const reuse=repeatLoad?.confirming===true;
          const owns=await FitnessClips.belongsTo(row.id,log.id);
          const priorExists=!reuse || await FitnessClips.belongsTo(repeatLoad.priorID,log.id);
          if(!dialog.open || !dialog.contains(form))return;
          if(reuse && (!priorExists || name!==repeatLoad.name || weight!==repeatLoad.read())){
            kg.value='';
            notice.textContent='上组记录已变化，请重新核对重量。';
            return;
          }
          if(!owns){notice.textContent='本机录像已移除，请关闭后重新查看。';return;}
          if(commitDraft){
            if(page()!=='camera' || old)return;
            commitDraft({name,sets:1,amount,kg:weight,unit:'次',videoClipID:row.id,...reviewData},selected,notice);
            return;
          }
          if(page()!=='result' || selectedResult?.id!==log.id)return;
          const latest={...defaults,...JSON.parse(localStorage.getItem(storageKey)||'{}')};
          const saved=latest.logs.find(item=>item.id===log.id);
          if(!saved || JSON.stringify(saved.entries)!==JSON.stringify(log.entries)){
            notice.textContent='这次训练已在其他页面修改，请关闭后重新核对。';return;
          }
          const updatedEntries=[...entries];
          if(selected){
            const {entry,index,offset}=selected;
            updatedEntries.splice(index,1,
              ...(offset?[{...entry,sets:offset}]:[]),
              {...entry,sets:1,amount,kg:weight,videoClipID:row.id,...reviewData},
              ...(entry.sets>offset+1?[{...entry,sets:entry.sets-offset-1}]:[]));
          }else{
            const entry={name,sets:1,amount,kg:weight,unit:'次',videoClipID:row.id,...reviewData};
            // Only automatic video-only logs have a known order. Do not
            // sort manual sets or move an entry whose source was deleted.
            const insert=saved.clipOrder && position>=0 && entries.every(e=>order.includes(e.videoClipID))
              ? entries.findIndex(e=>order.indexOf(e.videoClipID)>position):-1;
            updatedEntries.splice(insert<0?entries.length:insert,0,entry);
          }
          const next={...saved,entries:updatedEntries,...workoutTotals(updatedEntries),
            exercise:[...new Set(updatedEntries.map(e=>e.name))].join('、')};
          if(!persist({...latest,logs:latest.logs.map(item=>item.id===log.id?next:item)})){
            notice.textContent='本机存储空间不足，核对结果未保存。';return;
          }
          selectedResult=next;
          if(following && onward.checked)nextReview={owner:log.id,clip:following,continueReview:true};
          dialog.close();
          alertText(old?'已更新原来的一组':'已计入训练报告');
        }catch{notice.textContent='暂时无法读取录像或训练记录，请稍后重试。';}
        finally{submit.disabled=false;}
      };
      if(!commitDraft)onDialogClose(video,()=>{
        // Rendering revokes the report's blob URLs, including the next clip.
        if(dialog.open || !dialog.contains(video) || page()!=='result')return;
        try{data={...defaults,...JSON.parse(localStorage.getItem(storageKey)||'{}')};}catch{}
        render();
      });
    }
    const unique=id=>entries.filter(e=>e.videoClipID===id).length===1;
    return {linked,unique,open,captured:log.capturedClips};
  }

  function mountClips() {
    const region=document.getElementById('workout-clip');
    const id=page()==='workout'?current()?.id:selectedResult?.id;
    const request=nextReview;
    nextReview=null;
    if (region && id) {
      const review=page()==='result' && data.logs.includes(selectedResult)?videoReview(selectedResult):null;
      if(review && request?.owner===id)review.request=request;
      FitnessClips.mount(region,id,clipLink(id),review);
    }
  }
  window.addEventListener('fitness-clip-ready',()=>{
    if (page()==='profile') FitnessClips.mount(document.getElementById('all-local-clips'),null);
    else {
      document.getElementById('workout-entry')?.dispatchEvent(new Event('fitness-refresh-clips'));
      mountClips();
    }
  });

  return {start,addMovement,view,mount,mountClips,reviewTake,reviewedSet,resumeSummary,result,showResult,acceptsRecording,unit:unitFor,maxAmount,names:()=>catalog().map(e=>e.name),isActive:()=>!!current(),id:()=>current()?.id,name:()=>current()?.name};
})();

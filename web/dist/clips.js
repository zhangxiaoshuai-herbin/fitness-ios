'use strict';

const FitnessClips=(()=>{
  let opening, generation=0;
  let urls=[];
  function database() {
    if (!opening) opening=new Promise((resolve,reject)=>{
      const request=indexedDB.open('fitness-training-videos',1);
      request.onupgradeneeded=()=>{
        const clips=request.result.createObjectStore('clips',{keyPath:'id'});
        clips.createIndex('owner','owner');
      };
      request.onerror=()=>reject(request.error);
      request.onsuccess=()=>{
        const db=request.result;
        db.onversionchange=()=>{db.close();opening=null;};
        resolve(db);
      };
    }).catch(error=>{opening=null;throw error;});
    return opening;
  }
  async function transact(mode,action) {
    const db=await database();
    return new Promise((resolve,reject)=>{
      const tx=db.transaction('clips',mode);
      const request=action(tx.objectStore('clips'));
      tx.oncomplete=()=>resolve(request.result);
      tx.onabort=tx.onerror=()=>reject(tx.error || new Error('录像存储失败'));
    });
  }
  async function save(blob,owner,label,ext,imported=false) {
    const id=globalThis.crypto?.randomUUID?.() || Date.now()+'-'+Math.random().toString(36).slice(2);
    await transact('readwrite',table=>table.add({id,owner:owner||'standalone',label,ext,blob,imported,time:Date.now()}));
    return id;
  }
  function release() {
    generation++;
    for(const url of urls) URL.revokeObjectURL(url);
    urls=[];
  }
  function element(tag,text,cls) {
    const item=document.createElement(tag);
    if(text) item.textContent=text;
    if(cls) item.className=cls;
    return item;
  }
  function previewImport(file,owner,label,stillCurrent,onSave){
    const types={'video/mp4':'mp4','video/quicktime':'mov','video/webm':'webm','video/x-m4v':'m4v'};
    const ext=types[file.type] || file.name.split('.').pop().toLowerCase();
    if(!file.size || !['mp4','mov','webm','m4v'].includes(ext)){
      alertText('请选择非空的 MP4、MOV、M4V 或 WebM 录像。');return;
    }
    openDialog('导入本次训练录像','');
    const video=element('video'),status=element('small','正在读取本机录像…','muted');
    video.muted=true;video.controls=true;video.playsInline=true;video.preload='auto';
    video.style.cssText='width:100%;max-height:38vh;background:#000;border-radius:12px';
    const url=URL.createObjectURL(file);
    const submit=element('button','保存到本次训练','button primary');
    const group=element('section',null,'vspace');
    group.append(element('strong',label+' · 外部录像'),video,status,
      element('small','这段录像未校准机位。请核对动作和画面中的人员。录像仅保存在当前浏览器，可在报告里回看、标记和记组。','muted'),submit);
    dialog.append(group);
    status.setAttribute('role','status');
    submit.disabled=true;
    const visible=()=>dialog.open && group.isConnected;
    video.onloadeddata=()=>{
      if(!visible() || !video.videoWidth || !video.videoHeight)return;
      status.textContent=video.videoWidth+' × '+video.videoHeight+' · '+(file.size/1048576).toFixed(1)+' MB'+
        (Number.isFinite(video.duration)?' · '+video.duration.toFixed(1)+' 秒':'');
      submit.disabled=false;
    };
    video.onerror=()=>{
      if(!visible())return;
      status.textContent='当前浏览器不能播放这段录像，请尝试 H.264 格式的 MP4。';submit.disabled=true;
    };
    video.src=url;
    dialog.addEventListener('close',()=>{
      video.pause();video.removeAttribute('src');video.load();URL.revokeObjectURL(url);
    },{once:true});
    submit.onclick=async()=>{
      if(!visible() || submit.disabled)return;
      if(!stillCurrent()){status.textContent='这次训练已更新，请关闭后重新选择录像。';submit.disabled=true;return;}
      submit.disabled=true;video.pause();status.textContent='正在保存到本机…';
      try{
        // Slice strips the source file name and modification date from the stored blob.
        const mime=Object.keys(types).find(key=>types[key]===ext);
        await save(file.slice(0,file.size,mime),owner,label,ext,true);
        if(visible())dialog.close();
        onSave();
        alertText('已保存到本机录像库');
      }catch{
        if(visible()){status.textContent='未能保存录像，请确认本机空间和浏览器存储权限。';submit.disabled=false;}
      }
    };
  }
  function playbackTools(video){
    const tools=element('div',null,'clip-tools');
    tools.innerHTML='<button type="button" data-step="-0.25" aria-label="后退 0.25 秒">−0.25 秒</button>'+
      '<select aria-label="播放速度"><option value="0.25">0.25×</option><option value="0.5">0.5×</option><option value="1" selected>原速</option></select>'+
      '<button type="button" data-step="0.25" aria-label="前进 0.25 秒">+0.25 秒</button>';
    const speed=tools.querySelector('select');
    speed.onchange=()=>{video.playbackRate=Number(speed.value);};
    video.addEventListener('ratechange',()=>{
      if(![...speed.options].some(o=>Number(o.value)===video.playbackRate))
        speed.add(new Option(video.playbackRate+'×',String(video.playbackRate)));
      speed.value=String(video.playbackRate);
    });
    function ready(){
      for(const b of tools.querySelectorAll('button'))b.disabled=video.readyState<1 || !!video.error;
    }
    for(const b of tools.querySelectorAll('button'))b.onclick=()=>{
      video.pause();
      const end=Number.isFinite(video.duration)?video.duration:Infinity;
      video.currentTime=Math.max(0,Math.min(end,video.currentTime+Number(b.dataset.step)));
    };
    video.addEventListener('loadedmetadata',ready);
    video.addEventListener('error',ready);
    ready();
    return tools;
  }
  async function mount(region,owner,fallback='',review=null) {
    release();
    if (!region) return;
    const token=generation;
    region.innerHTML=fallback;
    let rows;
    try {
      rows=await transact('readonly',table=>owner===null?table.getAll():table.index('owner').getAll(owner));
    } catch { if(region.isConnected && !fallback) region.textContent='本机录像库暂不可用。'; return; }
    if (generation!==token || !region.isConnected) return;
    if (!rows.length) {
      if(review?.captured && !fallback)region.append(element('p','本机已找不到这次训练的原片。已记下的组次仍保留在报告里。','muted section-gap'));
      return;
    }
    const section=element('section',null,'panel section-gap vspace');
    section.append(element('h2',owner===null?'本机录像':'本次训练录像'));
    if(review) {
      const linkedCount=rows.filter(row=>review.linked(row.id)).length;
      section.append(element('small','本机保留 '+rows.length+' 段 · 已计入 '+linkedCount+' 段','muted'));
    }
    for(const row of rows.sort((a,b)=>b.time-a.time)) {
      const group=element('div',null,review?'vspace clip-detail':'vspace');
      const stamp=new Date(row.time).toLocaleString('zh-CN',{month:'numeric',day:'numeric',hour:'2-digit',minute:'2-digit'});
      const title=element('strong',(row.label||'训练录像')+' · '+stamp);
      const url=URL.createObjectURL(row.blob);urls.push(url);
      const actions=element('div',null,'actions');
      const play=element('button','回看',review?'button primary compact':'button quiet compact');
      play.type='button';
      play.onclick=()=>{
        openDialog('回看训练录像','');
        const video=element('video');video.src=url;video.controls=true;video.playsInline=true;
        video.style.cssText='width:100%;max-height:65vh;background:#000';
        dialog.append(video,playbackTools(video));
        if(review) review.open(row,video);
        dialog.addEventListener('close',()=>{video.pause();video.removeAttribute('src');video.load();},{once:true});
      };
      const download=element('a','下载','button quiet compact');download.href=url;download.download='训练录像-'+row.time+'.'+row.ext;
      const remove=element('button','删除','button quiet compact');remove.type='button';
      remove.onclick=()=>{
        openDialog('删除这段本机录像？','<p>删除后，此浏览器中的原片将被移除。</p>');
        const confirm=element('button','删除录像','button quiet compact');confirm.type='button';dialog.append(confirm);
        confirm.onclick=async()=>{
          confirm.disabled=true;
          try {
            await transact('readwrite',table=>table.delete(row.id));
            FitnessCamera.forgetClip(row.id);
            if(dialog.contains(confirm))dialog.close();
            await mount(region,owner,fallback,review);
          } catch {confirm.disabled=false;alertText('录像删除失败，请重试。');}
        };
      };
      actions.append(play,download,remove);group.append(title);
      if(row.imported)group.append(element('small','外部录像 · 未校准机位','muted'));
      const linked=review?.linked(row.id);
      if(linked)group.append(element('small','已计入 · '+linked.name+' '+linked.amount+' 次','clip-linked'));
      else if(review)group.append(element('small','回看后可核对次数并记组','muted'));
      group.append(actions);section.append(group);
    }
    region.append(section);
  }
  function count(owner) {
    return transact('readonly',table=>table.index('owner').count(owner));
  }
  async function belongsTo(id,owner) {
    const row=await transact('readonly',table=>table.get(id));
    return !!row && row.owner===owner;
  }
  return {save,mount,release,count,belongsTo,previewImport};
})();

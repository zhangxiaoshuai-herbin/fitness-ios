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
  async function save(blob,owner,label,ext) {
    const id=globalThis.crypto?.randomUUID?.() || Date.now()+'-'+Math.random().toString(36).slice(2);
    await transact('readwrite',table=>table.add({id,owner:owner||'standalone',label,ext,blob,time:Date.now()}));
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
  async function mount(region,owner,fallback='') {
    release();
    if (!region) return;
    const token=generation;
    region.innerHTML=fallback;
    let rows;
    try {
      rows=await transact('readonly',table=>owner===null?table.getAll():table.index('owner').getAll(owner));
    } catch { if(region.isConnected && !fallback) region.textContent='本机录像库暂不可用。'; return; }
    if (generation!==token || !region.isConnected || !rows.length) return;
    const section=element('section',null,'panel section-gap vspace');
    section.append(element('h2',owner===null?'本机录像':'本次训练录像'));
    for(const row of rows.sort((a,b)=>b.time-a.time)) {
      const group=element('div',null,'vspace');
      const stamp=new Date(row.time).toLocaleString('zh-CN',{month:'numeric',day:'numeric',hour:'2-digit',minute:'2-digit'});
      const title=element('strong',(row.label||'训练录像')+' · '+stamp);
      const url=URL.createObjectURL(row.blob);urls.push(url);
      const actions=element('div',null,'actions');
      const play=element('button','回看','button quiet compact');
      play.type='button';
      play.onclick=()=>{
        openDialog('回看训练录像','');
        const video=element('video');video.src=url;video.controls=true;video.playsInline=true;
        video.style.cssText='width:100%;max-height:65vh;background:#000';
        dialog.append(video);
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
            await mount(region,owner,fallback);
          } catch {confirm.disabled=false;alertText('录像删除失败，请重试。');}
        };
      };
      actions.append(play,download,remove);group.append(title,actions);section.append(group);
    }
    region.append(section);
  }
  function count(owner) {
    return transact('readonly',table=>table.index('owner').count(owner));
  }
  return {save,mount,release,count};
})();

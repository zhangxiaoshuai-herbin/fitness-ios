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
  function openingFields(owner,imported,hint){
    if(!owner || owner==='standalone' || imported || hint?.owner!==owner || !hint.subjectHint)return {};
    const {x,y,width,height}=hint.subjectHint;
    const ms=hint.subjectHintMs;
    if(![x,y,width,height].every(Number.isFinite) || x<0 || y<0 || width<=0 || height<=0 ||
       x+width>1 || y+height>1 || !Number.isSafeInteger(ms) || ms<0 || ms>1000)return {};
    // Only the original-image rectangle and offset live alongside this blob.
    return {subjectHint:{x,y,width,height},subjectHintMs:ms};
  }
  async function save(blob,owner,label,ext,imported=false,hint=null) {
    const id=globalThis.crypto?.randomUUID?.() || Date.now()+'-'+Math.random().toString(36).slice(2);
    const opening=openingFields(owner,imported,hint);
    await transact('readwrite',table=>table.add({id,owner:owner||'standalone',label,ext,blob,imported,time:Date.now(),...opening}));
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
    onDialogClose(video,()=>{
      video.pause();video.removeAttribute('src');video.load();URL.revokeObjectURL(url);
    });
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
  // Show the confirmed location only on the original opening frame.
  // A recording can outlive its workout. This is not a continuing identity.
  function openingReview(row,video) {
    const {subjectHint:box,subjectHintMs:ms}=openingFields(row.owner,row.imported,row);
    if(!box)return;
    const frame=element('div',null,'opening-review'),mark=element('i');
    const button=element('button','核对开录时的位置','opening-jump');
    mark.hidden=true;mark.setAttribute('aria-hidden','true');
    button.type='button';button.disabled=video.readyState<1;
    video.before(frame);frame.append(video,mark);frame.after(button);
    let showing=false;
    function hide(){
      showing=false;mark.hidden=true;
      button.textContent='核对开录时的位置';
      button.setAttribute('aria-pressed','false');
    }
    function paint(){
      if(!showing || !video.isConnected || video.seeking || video.readyState<2)return;
      if(!video.paused || Math.abs(video.currentTime-ms/1000)>.055){hide();return;}
      const w=video.clientWidth,h=video.clientHeight,scale=Math.min(w/video.videoWidth,h/video.videoHeight);
      const width=video.videoWidth*scale,height=video.videoHeight*scale;
      if(!width || !height)return;
      Object.assign(mark.style,{left:((w-width)/2+box.x*width)+'px',top:((h-height)/2+box.y*height)+'px',
        width:box.width*width+'px',height:box.height*height+'px'});
      mark.hidden=false;
      button.textContent='只标出开录时的位置 · 收起';
      button.setAttribute('aria-pressed','true');
    }
    button.onclick=()=>{
      if(showing){hide();return;}
      video.pause();showing=true;
      try{video.currentTime=ms/1000;paint();}catch{hide();button.disabled=true;}
    };
    video.addEventListener('loadedmetadata',()=>{button.disabled=ms>video.duration*1000;});
    video.addEventListener('error',()=>{hide();button.disabled=true;});
    video.addEventListener('play',hide);
    video.addEventListener('seeking',()=>{mark.hidden=true;});
    video.addEventListener('seeked',paint);
    video.addEventListener('loadeddata',paint);
    const observer=new ResizeObserver(paint);
    observer.observe(video);
    onDialogClose(video,()=>observer.disconnect());
  }
  function playbackTools(video,bounds=null){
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
      const [start,end]=bounds?bounds():[0,Number.isFinite(video.duration)?video.duration:Infinity];
      video.currentTime=Math.max(start,Math.min(end,video.currentTime+Number(b.dataset.step)));
    };
    video.addEventListener('loadedmetadata',ready);
    video.addEventListener('error',ready);
    ready();
    return tools;
  }
  // Manual marks only delimit return-to-return intervals. They cannot tell us
  // how much of each interval was spent moving or resting.
  function returnIntervals(entry){
    const marks=entry?.returnMarksMs,range=entry?.reviewRangeMs;
    if(!Array.isArray(marks)||marks.length<2||marks.length>999)return null;
    if(range!=null&&(!Array.isArray(range)||range.length!==2||!range.every(Number.isSafeInteger)||
       range[0]<0||range[1]-range[0]<500))return null;
    if(marks.some((t,i)=>!Number.isSafeInteger(t)||t<0||(i>0&&t<=marks[i-1])))return null;
    const points=marks.map((t,i)=>({t,index:i+1})).filter(({t})=>!range||(range[0]<=t&&t<=range[1]));
    if(points.length<2)return null;
    if(points.length!==entry.amount)return {warning:'标记数和记录次数不同，请回看核对后再比较间隔。'};
    const pairs=points.slice(1).map(({t,index},i)=>({index,from:points[i].t,to:t,ms:t-points[i].t}));
    if(pairs.some(p=>p.ms<500))return {warning:'有两个回位标记相隔不到 0.5 秒，请回看确认是否重复标记。'};
    const sorted=pairs.map(p=>p.ms).sort((a,b)=>a-b);
    const median=(sorted[Math.floor((pairs.length-1)/2)]+sorted[Math.floor(pairs.length/2)])/2;
    return {pairs,median,max:sorted.at(-1),min:sorted[0],excerpt:!!range};
  }
  const intervalSeconds=ms=>(Math.round(ms/100)/10).toFixed(1)+' 秒';
  const intervalLabel=p=>'第 '+(p.index-1)+'–'+p.index+' 次';
  function intervalRows(info,select){
    const list=element('div',null,'timing-rows');
    for(const [i,pair] of info.pairs.entries()){
      const button=element('button');button.type='button';
      button.setAttribute('aria-label','回看'+intervalLabel(pair)+'回位之间的 '+intervalSeconds(pair.ms));
      const track=element('span',null,'timing-track');
      track.setAttribute('aria-hidden','true');
      track.style.setProperty('--width',100*pair.ms/info.max+'%');
      track.style.setProperty('--median',100*info.median/info.max+'%');
      button.append(element('span',intervalLabel(pair)),track,element('span',intervalSeconds(pair.ms)));
      button.onclick=()=>select(i);
      list.append(button);
    }
    return list;
  }
  function intervalPanel(record,url){
    const info=returnIntervals(record);
    if(!info)return null;
    if(info.warning)return element('small',info.warning,'muted timing-warning');
    const panel=element('section',null,'timing-panel');
    const heading=element('div',null,'timing-heading');
    heading.append(element('strong',info.excerpt?'选段回位间隔':'回位间隔'),
      element('span',(info.pairs.length===1?'间隔 ':'中位 ')+intervalSeconds(info.median)));
    const high=info.pairs.findIndex(p=>p.ms===info.max);
    const summary=info.pairs.length===1?'点下方回看两次标记之间的画面。':
      info.max-info.min>=500?intervalLabel(info.pairs[high])+'之间间隔最长，比最短多 '+intervalSeconds(info.max-info.min)+'。':
      info.max===info.min?info.pairs.length+' 段间隔相同。':'最长和最短间隔相差不到 0.5 秒。';
    const rows=intervalRows(info,i=>playInterval(url,info,i));
    if(info.max-info.min>=500)rows.children[high].classList.add('timing-high');
    panel.append(heading,element('span',summary),rows,element('small','回位间隔含停留时间。竖线表示中位数，点一行循环回看。','muted'));
    return panel;
  }

  function playInterval(url,info,selected){
    openDialog('回位间隔','');
    const video=element('video');video.playsInline=true;video.muted=true;
    video.className='timing-video';video.preload='auto';
    const controls=playbackTools(video,()=>[info.pairs[selected].from/1000,info.pairs[selected].to/1000]);
    const panel=element('section',null,'timing-panel timing-review');
    const label=element('strong'),repeat=element('button','循环回看','button primary compact');
    repeat.type='button';repeat.disabled=true;
    const head=element('div',null,'timing-heading');
    const note=element('small','间隔包含停留时间。切换回看区间不会改变训练记录。','muted');
    head.append(label,repeat);
    const rows=intervalRows(info,i=>choose(i));
    panel.append(head,rows,note);
    dialog.append(video,controls,panel);
    let raf=0,playing=false,version=0;
    function pause(){
      playing=false;version++;cancelAnimationFrame(raf);
      repeat.textContent='循环回看';repeat.setAttribute('aria-pressed','false');
      video.pause();
    }
    function play(){
      const current=version;
      video.play().catch(()=>{
        if(current!==version||!dialog.open)return;
        pause();note.textContent='播放暂停，请点「循环回看」重试。';
      });
    }
    function advance(){
      if(!playing||!dialog.open||!video.isConnected){pause();return;}
      const pair=info.pairs[selected];
      if(!video.seeking&&(video.ended||video.currentTime*1000>=pair.to||video.currentTime*1000<pair.from-5)){
        video.currentTime=pair.from/1000;
        if(video.paused)play();
      }
      raf=requestAnimationFrame(advance);
    }
    function start(){
      if(playing||repeat.disabled)return;
      const pair=info.pairs[selected];
      if(video.currentTime*1000<pair.from||video.currentTime*1000>=pair.to-5)video.currentTime=pair.from/1000;
      playing=true;repeat.textContent='暂停';repeat.setAttribute('aria-pressed','true');
      play();advance();
    }
    function choose(i){
      pause();selected=i;
      const pair=info.pairs[i];
      label.textContent=intervalLabel(pair)+' · '+intervalSeconds(pair.ms);
      Array.from(rows.children).forEach((button,k)=>button.setAttribute('aria-pressed',String(i===k)));
      rows.scrollTop=rows.children[i].offsetTop-Math.max(0,(rows.clientHeight-rows.children[i].offsetHeight)/2);
      repeat.disabled=video.readyState<1||!!video.error||(Number.isFinite(video.duration)&&pair.to>Math.round(video.duration*1000));
      if(repeat.disabled){note.textContent='无法读取这段时间，请关闭后用「回看」核对原片。';return;}
      video.currentTime=pair.from/1000;
      if(!document.hidden)start();
    }
    repeat.onclick=()=>playing?pause():start();
    controls.addEventListener('click',event=>{if(event.target.closest('[data-step]'))pause();},true);
    video.addEventListener('loadedmetadata',()=>{if(dialog.open&&video.isConnected)choose(selected);},{once:true});
    video.addEventListener('pause',()=>{if(!video.ended&&playing&&video.paused)pause();});
    video.addEventListener('error',()=>{pause();repeat.disabled=true;note.textContent='无法播放这段录像，请检查本机文件。';});
    function visibility(){if(document.hidden)pause();}
    document.addEventListener('visibilitychange',visibility);
    onDialogClose(video,()=>{
      document.removeEventListener('visibilitychange',visibility);
      pause();video.removeAttribute('src');video.load();
    });
    video.src=url;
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
    // The profile library stays newest-first. A report follows the order
    // in which clips were saved, even when reviewed in reverse.
    rows.sort((a,b)=>review?a.time-b.time:b.time-a.time);
    const sequence=review && rows.length>1;
    const order=rows.map(row=>row.id);
    const index=sequence?element('div',null,'clip-series'):null;
    if(index){
      index.setAttribute('role','group');
      index.setAttribute('aria-label','按保存顺序查看录像');
      section.append(index);
    }
    const request=review?.request;
    if(review)delete review.request;
    const moments=[];
    let directReview;
    for(const [i,row] of rows.entries()) {
      const group=element('div',null,review?'vspace clip-detail':'vspace');
      const stamp=new Date(row.time).toLocaleString('zh-CN',{month:'numeric',day:'numeric',hour:'2-digit',minute:'2-digit'});
      const part='第 '+(i+1)+' 段';
      const title=element('strong',(sequence?part+' · ':'')+(row.label||'训练录像')+' · '+stamp);
      const url=URL.createObjectURL(row.blob);urls.push(url);
      const actions=element('div',null,'actions');
      const play=element('button','回看',review?'button primary compact':'button quiet compact');
      play.type='button';
      play.onclick=()=>{
        openDialog(sequence?'回看训练录像 · '+part:'回看训练录像','');
        const video=element('video');video.src=url;video.controls=true;video.playsInline=true;
        video.style.cssText='width:100%;max-height:65vh;background:#000';
        dialog.append(video,playbackTools(video));
        if(review)review.open(row,video,order);
        openingReview(row,video);
        onDialogClose(video,()=>{video.pause();video.removeAttribute('src');video.load();});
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
            if(region.isConnected && !review && owner){
              document.getElementById('workout-entry')?.dispatchEvent(new Event('fitness-refresh-clips'));
            }
            await mount(region,owner,fallback,review);
          } catch {confirm.disabled=false;alertText('录像删除失败，请重试。');}
        };
      };
      actions.append(play,download,remove);group.append(title);
      if(row.imported)group.append(element('small','外部录像 · 未校准机位','muted'));
      const linked=review?.linked(row.id);
      if(index){
        const jump=element('button',null,linked?'checked':'');
        jump.type='button';
        const result=linked?linked.amount+' 次'+(linked.kg!=null?' · '+linked.kg+' kg':''):'待核对';
        jump.append(element('span',part),element('b',result));
        jump.setAttribute('aria-label',part+' '+(linked?.name||row.label||'训练录像')+' '+result);
        group.tabIndex=-1;
        jump.onclick=()=>{
          group.focus({preventScroll:true});
          group.scrollIntoView({block:'start'});
        };
        index.append(jump);
      }
      const requested=request?.clip===row.id && row.owner===owner && !linked;
      if(requested && request.continueReview)directReview=()=>play.click();
      if(linked)group.append(element('small','已计入 · '+linked.name+' '+linked.amount+' 次','clip-linked'));
      else if(review)group.append(element('small','回看后可核对次数并记组','muted'));
      const hasReview=!!ClipCount.savedReview(linked);
      if(review && ClipCount.supports(linked?.name||row.label) && !hasReview){
        const analyze=element('button','分析动作','button quiet compact');
        const run=verified=>{
          play.click();
          ClipCount.startReview(dialog.querySelector('#count-start'),verified);
        };
        analyze.type='button';analyze.onclick=()=>run(false);
        play.className='button quiet compact';
        analyze.className='button primary compact';
        actions.prepend(analyze);
        if(requested && (request.continueReview ||
           (rows.length===1 && row.subjectHint && !row.imported))){
          directReview=()=>run(!request.continueReview && request.verified===true);
        }
      }
      if(hasReview){
        const moment=ClipCount.summary(group,linked,play,url,row.blob);
        if(moment && index && row.owner===owner && review.unique(row.id))
          moments.push({...moment,number:i+1});
      }
      const timing=intervalPanel(linked,url);
      if(timing && hasReview && !timing.classList.contains('timing-warning')){
        const more=element('details',null,'coach-details');
        more.append(element('summary','查看回位间隔'),timing);group.append(more);
      }else if(timing)group.append(timing);
      group.append(actions);section.append(group);
    }
    if(index && moments.length)ClipCount.highlight(index,moments);
    region.append(section);
    if(directReview && !dialog.open && !document.hidden)directReview();
  }
  function count(owner) {
    return transact('readonly',table=>table.index('owner').count(owner));
  }
  async function reviewTake(clip,review,current) {
    const row=await transact('readonly',table=>table.get(clip.id));
    if(!current() || dialog.open)return;
    if(!row || row.owner!==clip.owner || row.imported || !ClipCount.supports(row.label))
      throw Error('Original recording unavailable');
    openDialog('这组练得怎么样','<small class="muted">录像已结束，摄像头仍在取景。关闭后可接着拍。</small>');
    const url=URL.createObjectURL(row.blob),video=element('video');
    video.src=url;video.controls=true;video.playsInline=true;
    video.style.cssText='width:100%;max-height:32vh;background:#000';
    dialog.append(video,playbackTools(video));
    onDialogClose(video,()=>{
      video.pause();video.removeAttribute('src');video.load();URL.revokeObjectURL(url);
    });
    review.open(row,video,[row.id]);
    openingReview(row,video);
    ClipCount.startReview(dialog.querySelector('#count-start'),!!row.subjectHint && clip.verified===true);
    return video;
  }
  async function belongsTo(id,owner) {
    const row=await transact('readonly',table=>table.get(id));
    return !!row && row.owner===owner;
  }
  return {save,mount,release,count,belongsTo,previewImport,reviewTake};
})();

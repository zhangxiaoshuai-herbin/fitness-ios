'use strict';

// Compare positions in two confirmed repetitions of the same recording.
// Phase is piecewise linear, with each repetition's own low point at 50%.
const RepCompare=(()=>{
  const duration=c=>c.end-c.start;
  function pair(cycles){
    for(const [value,min] of [[c=>c.angle,15],[duration,450]]){
      const values=cycles.map(value),low=Math.min(...values),high=Math.max(...values);
      if(high-low>=min)return [values.indexOf(low),values.indexOf(high)].sort((a,b)=>a-b);
    }
    return [0,cycles.length-1];
  }
  function at(c,phase){
    const [a,b]=phase<=50?[c.start,c.bottom]:[c.bottom,c.end];
    return Math.round(a+(b-a)*(phase<=50?phase:phase-50)/50);
  }
  function label(phase,movement){
    return phase===0?'起始':phase===50?'最低点':phase===100?'回位':
      phase<50?'下放 '+(phase*2)+'%':(movement==='俯卧撑'?'撑起 ':'起身 ')+((phase-50)*2)+'%';
  }
  function open(group,url,review,blob){
    const {cycles,movement}=review;
    if(!group.isConnected || !url || cycles.length<2 || dialog.open || document.hidden)return;
    const picked=pair(cycles);
    openDialog('两次对照','');
    const root=document.createElement('section');
    root.className='rep-compare';
    root.innerHTML='<div class="compare-pair"></div>'+
      '<div class="compare-track"><input type="range" min="0" max="100" value="50" step="1" aria-label="两次动作的共同进度">'+
      '<div class="compare-anchors"><button type="button" data-phase="0">起始</button>'+
      '<button type="button" data-phase="50">最低点</button><button type="button" data-phase="100">回位</button></div></div>'+
      '<div class="compare-note" role="status"></div><small>拖动滑块看同一动作阶段。两次分别按最低点对齐，时间和角度为录像估算。</small>';
    const grid=root.querySelector('.compare-pair'),slider=root.querySelector('input');
    const note=root.querySelector('.compare-note'),anchors=root.querySelectorAll('[data-phase]');
    const slots=picked.map((idx,side)=>{
      const card=document.createElement('div');
      card.className='compare-card';
      card.innerHTML='<div><select></select><span></span></div><div class="compare-picture"></div>';
      const select=card.querySelector('select');
      select.setAttribute('aria-label','对照动作 '+(side+1));
      cycles.forEach((_,i)=>select.add(new Option('第 '+(i+1)+' 次',String(i))));
      select.selectedIndex=idx;
      select.disabled=cycles.length===2;
      select.onchange=()=>{
        const next=select.selectedIndex;
        if(next<0 || next>=cycles.length)return;
        if(next===picked[1-side]){
          picked[1-side]=picked[side];
          slots[1-side].select.selectedIndex=picked[side];
        }
        picked[side]=next;
        request();
      };
      grid.append(card);
      return {select,stats:card.querySelector('span'),picture:card.lastElementChild};
    });
    dialog.append(root);
    dialog.scrollTop=0;
    // One local decoder, no second copy of the clip or persisted stills.
    const video=document.createElement('video');
    video.muted=true;video.playsInline=true;video.preload='auto';
    const controller=new AbortController(),signal=controller.signal;
    const alive=()=>!signal.aborted && dialog.open && group.isConnected && root.isConnected && !document.hidden;
    const observer=new MutationObserver(()=>{if(!alive())dispose();});
    observer.observe(document.body,{childList:true,subtree:true});
    function dispose(){
      if(signal.aborted)return;
      observer.disconnect();
      controller.abort();
      document.removeEventListener('visibilitychange',visibility);
      dialog.removeEventListener('close',dispose);
      video.pause();video.removeAttribute('src');video.load();
      for(const slot of slots)slot.picture.replaceChildren();
      if(dialog.open && root.isConnected)dialog.close();
    }
    function visibility(){if(document.hidden)dispose();}
    document.addEventListener('visibilitychange',visibility);
    dialog.addEventListener('close',dispose,{once:true});
    function wait(type,action){
      return new Promise((ok,no)=>{
        const timer=setTimeout(fail,6500);
        function done(){
          clearTimeout(timer);
          signal.removeEventListener('abort',fail);
          video.removeEventListener(type,done);
          video.removeEventListener('error',fail);
          if(alive() && !video.error)ok();else no();
        }
        function fail(){no();done();}
        signal.addEventListener('abort',fail,{once:true});
        video.addEventListener(type,done);
        video.addEventListener('error',fail);
        try{action();}catch{fail();}
      });
    }
    const direct=globalThis.trainingCompareReader?.(video,blob,signal);
    async function frame(ms){
      const t=ms/1000;
      if(!alive() || !Number.isFinite(t) || t<0 || t>video.duration)throw Error('range');
      const scale=Math.min(1,900/Math.max(video.videoWidth,video.videoHeight));
      const canvas=document.createElement('canvas');
      canvas.width=Math.round(video.videoWidth*scale);canvas.height=Math.round(video.videoHeight*scale);
      if(direct){
        await direct(canvas,t);
        return canvas;
      }
      if(video.seeking || Math.abs(video.currentTime-t)>.0001){
        await wait('seeked',()=>{video.currentTime=t;});
        // Allow a compositor refresh before copying the seeked picture.
        await new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve)));
      }
      if(!alive() || video.readyState<2 || video.seeking || Math.abs(video.currentTime-t)>.03)throw Error('frame');
      const ctx=canvas.getContext('2d',{alpha:false});
      ctx.drawImage(video,0,0,canvas.width,canvas.height);
      return canvas;
    }
    let revision=0,running=false,ready=false;
    function error(){
      if(!alive())return;
      root.dataset.state='error';
      note.textContent='这段画面暂时读不到。关闭对照后，可点「回看」检查原片。';
      for(const s of slots){s.picture.replaceChildren();s.stats.textContent='';}
    }
    async function render(){
      if(running || !ready || !alive())return;
      running=true;
      try{
        while(alive()){
          const ticket=revision,phase=Number(slider.value);
          const chosen=picked.map(i=>cycles[i]),times=chosen.map(c=>at(c,phase));
          let a,b;
          try{
            a=await frame(times[0]);
            if(ticket!==revision)continue;
            b=await frame(times[1]);
          }catch{
            if(ticket!==revision)continue;
            error();break;
          }
          if(!alive())return;
          if(ticket!==revision)continue;
          // Publish both sides together, never a mixture of old and new seeks.
          const joint=movement==='俯卧撑'?'肘':'膝';
          slots.forEach((s,i)=>{
            const c=chosen[i],image=i?b:a;
            const stamp=(times[i]/1000).toFixed(2)+' 秒';
            image.setAttribute('role','img');
            image.setAttribute('aria-label','第 '+(picked[i]+1)+' 次，'+label(phase,movement)+'，原片 '+stamp);
            image.dataset.ms=String(times[i]);
            s.picture.replaceChildren(image);
            s.stats.textContent=stamp+' · '+(phase===50?joint+'角约 '+c.angle+'°':'全程 '+(duration(c)/1000).toFixed(1)+' 秒');
          });
          const delta=Math.abs(duration(chosen[0])-duration(chosen[1]));
          const slow=duration(chosen[0])>duration(chosen[1])?0:1;
          note.textContent=label(phase,movement)+' · '+(delta<100?'两次用时相近':'第 '+(picked[slow]+1)+' 次慢了 '+(delta/1000).toFixed(1)+' 秒');
          root.dataset.state='ready';
          break;
        }
      }finally{running=false;}
    }
    function request(){
      if(!alive())return;
      revision++;
      const phase=Number(slider.value);
      slider.setAttribute('aria-valuetext',label(phase,movement));
      anchors.forEach(b=>b.setAttribute('aria-pressed',String(Number(b.dataset.phase)===phase)));
      root.dataset.state='loading';
      note.textContent='正在定位'+label(phase,movement)+'…';
      for(const s of slots)s.stats.textContent='';
      void render();
    }
    slider.oninput=request;
    anchors.forEach(b=>b.onclick=()=>{slider.value=b.dataset.phase;request();});
    request();
    wait('loadeddata',()=>{video.src=url;}).then(()=>{
      if(!alive())return;
      ready=true;void render();
    }).catch(()=>{
      error();
      for(const el of root.querySelectorAll('input,button,select'))el.disabled=true;
    });
  }
  return {open,pair,at};
})();

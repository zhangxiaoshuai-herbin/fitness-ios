'use strict';

// Every run is tied to a single dialog, range, user choice and video.
// Pose data stays in a disposable Worker. Only explicit adoption adds marks.
const ClipCount=(()=>{
  const kinds=new Map([['徒手深蹲','squat'],['杠铃背蹲','squat'],['俯卧撑','pushup']]);
  const supports=name=>kinds.has(name);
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
    return supports(name) && review?.movement===name && Array.isArray(c) && c.length>0 &&
      c.length===amount && c.length===times.length && JSON.stringify(review.range)===JSON.stringify(bounds) &&
      c.every((r,i)=>r && [r.start,r.bottom,r.end,r.angle].every(Number.isSafeInteger) &&
        r.start>=0 && r.start<r.bottom && r.bottom<r.end && r.angle>0 && r.angle<=115 &&
        r.end===times[i] && (!i || r.start>=c[i-1].end) &&
        (!bounds || (r.start>=bounds[0] && r.end<=bounds[1])));
  }
  function advice(review){
    const c=review.cycles;
    const joint=kinds.get(review.movement)==='pushup'?'肘':'膝';
    const bends=c.map(r=>r.angle), min=Math.min(...bends),max=Math.max(...bends);
    const duration=c.map(r=>r.end-r.start);
    const fast=Math.min(...duration),slow=Math.max(...duration);
    const sec=t=>(t/1000).toFixed(1)+' 秒';
    if(c.length===1)return '这次用时 '+sec(fast)+'。点开最低点，核对'+joint+'部和髋部是否都在画面里。';
    if(max-min>=15)return '第 '+(bends.indexOf(max)+1)+' 次的'+joint+'部弯曲较少。和第 '+(bends.indexOf(min)+1)+' 次对照，先排除拍摄角度变化，再看动作幅度是否一致。';
    if(slow-fast>=Math.max(450,fast*.25))return '第 '+(duration.indexOf(slow)+1)+' 次用时 '+sec(slow)+'，比最快一次多 '+sec(slow-fast)+'。回看最低点，看看有没有额外停顿。';
    return '这组每次用时 '+sec(fast)+' 至 '+sec(slow)+'，节奏接近。下组可以沿用这个节奏，留意最后一次的动作幅度。';
  }
  function summary(group,entry,play,url,blob){
    const r=entry.motionReview,range=entry.reviewRangeMs??null;
    const times=(entry.returnMarksMs||[]).filter(ms=>!range || (ms>=range[0] && ms<=range[1]));
    if(!valid(r,entry.name,times,entry.amount,range))return;
    const panel=element('section','motion-summary');
    panel.append(element('b','','动作回顾 · '+entry.amount+' 次'),element('p','',advice(r)));
    const buttons=element('div','count-times');
    r.cycles.forEach((c,i)=>buttons.append(button('', '第 '+(i+1)+' 次 · '+((c.end-c.start)/1000).toFixed(1)+' 秒',()=>{
      play.click();
      const video=dialog.querySelector('video');
      const go=()=>{video.pause();video.currentTime=c.bottom/1000;};
      if(video.readyState)go();else video.addEventListener('loadedmetadata',go,{once:true});
    })));
    panel.append(buttons,element('small','','点一次看屈曲最深的画面。时间为录像估算。'));
    if(r.cycles.length>=2 && url){
      const compare=button('','两次对照',()=>RepCompare.open(group,url,r,blob));
      compare.className='compare-open';
      panel.append(compare);
    }
    group.append(panel);
  }

  function mount({video,form,bar,range,clock,row,hasMarks,apply}){
    const panel=element('section','clip-count'),note=element('p','count-note');
    note.setAttribute('role','status');
    const movement=form.elements.movement;
    const start=button('count-start','分析这组',begin);
    const cancel=button('count-cancel','取消',()=>reset('已取消，录像和记录未改动。'));
    const head=element('div','count-head'),area=element('div','count-area');
    const title=element('b','','动作分析');
    head.append(title,start,cancel);panel.append(head,note,area);bar.before(panel);
    const player=video;
    const tools=[player,...dialog.querySelectorAll('.clip-tools,.opening-jump')];
    let active=null;
    function state(value){
      panel.dataset.state=value;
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
      clearTimeout(job.pickTimeout);job.controller.abort();job.worker?.terminate();
      job.source.pause();job.source.removeAttribute('src');job.source.load();
      job.canvas.width=job.canvas.height=0;
    }
    function reset(message){
      release();area.replaceChildren();state('idle');panel.hidden=!supports(movement.value);
      title.textContent='动作分析';start.textContent='分析这组';
      note.textContent=message||'核对本人后在本机数次数，录像不上传。';
    }
    const change=()=>reset();
    const hide=()=>{if(document.hidden && active)reset('已暂停。回到本页后可以重新分析。');};
    const observer=new MutationObserver(()=>{if(!panel.isConnected)dispose();});
    observer.observe(dialog,{childList:true});
    function dispose(){
      observer.disconnect();release();movement.removeEventListener('change',change);
      document.removeEventListener('visibilitychange',hide);
      dialog.removeEventListener('close',dispose);
    }
    movement.addEventListener('change',change);
    document.addEventListener('visibilitychange',hide);
    dialog.addEventListener('close',dispose);
    reset();

    function result(job,data,stop){
      if(job!==active)return;
      const review={movement:job.name,range:range.read(),cycles:data.cycles,from:job.from};
      const partial=!!(stop||data.partial);
      const n=data.marks.length;
      const trusted=!partial && valid(review,job.name,data.marks,n,review.range);
      const duration=((performance.now()-job.began)/1000).toFixed(1);
      release();area.replaceChildren();state('done');
      title.textContent=trusted?'完整回位 '+n+' 次':'需要核对';
      start.textContent='重新分析';
      note.textContent=trusted?advice(review):(stop||data.reason||'未确认完整动作。')+
        (n?' 有 '+n+' 个回位可核对。':'')+' 请手动核对次数。';
      const times=element('div','count-times');
      const seek=t=>{range.stop();video.pause();video.currentTime=t/1000;video.scrollIntoView({block:'nearest'});};
      data.cycles.forEach((c,i)=>{
        const b=button('',(i+1)+' · '+clock(c.end),()=>seek(c.end));
        b.setAttribute('aria-label','第 '+(i+1)+' 次回位 '+clock(c.end));
        times.append(b);
      });
      if(n){
        const grid=element('div','motion-columns');
        const left=element('div'),right=element('div');
        left.append(element('small','','回位时间'),times);
        right.append(element('small','',kinds.get(job.name)==='squat'?'最低点 · 膝角':'最低点 · 肘角'));
        grid.append(left,right);area.append(grid);
      }
      const bends=element('div','count-bottom');
      for(const [i,c] of data.cycles.entries()){
        const bend=button('', '约 '+c.angle+'°',()=>seek(c.bottom));
        bend.setAttribute('aria-label','查看第 '+(i+1)+' 次最低点，约 '+c.angle+' 度');
        bends.append(bend);
      }
      if(n){
        area.querySelector('.motion-columns').lastChild.append(bends);
        area.append(element('small','','点数字回看。角度受机位影响。分析用时 '+duration+' 秒。'));
        if(job.from>(review.range?.[0]??0)+30)area.append(element('small','','分析起点 '+clock(job.from)+'，此前的画面未计入。'));
      }
      if(job.at!=null)area.append(button('count-break','查看中断处 '+clock(job.at),()=>seek(job.at)));
      if(!stop && data.partial && Number.isSafeInteger(data.pendingBottom) && data.pendingBottom>=job.from){
        const label=kinds.get(job.name)==='squat'?'回看末次下蹲':'回看末次下放';
        area.append(button('count-pending',label+' '+clock(data.pendingBottom),()=>seek(data.pendingBottom)));
      }
      if(!trusted)return;
      if(hasMarks()){area.append(element('small','','已有手动标记，已保留原记录。'));return;}
      const adopt=button('count-apply','采用 '+n+' 次',()=>{
        if(movement.value!==job.name || !apply(review)){
          adopt.disabled=true;note.textContent='已保留原标记，请手动核对。';return;
        }
        reset('核对动作和组别后保存。');
        title.textContent='已采用 '+n+' 次';
        start.textContent='重新分析';
        form.scrollIntoView({block:'nearest'});
      });
      area.append(adopt);
    }
    async function begin(){
      if(active || !supports(movement.value))return;
      reset();range.stop();video.pause();
      const source=element('video'), canvas=element('canvas'),controller=new AbortController();
      const job=active={source,canvas,controller,name:movement.value};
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
          clean=setup(finish,abort);
        });
      }
      const media=(event,fn)=>wait((ok,no)=>{
        source.addEventListener(event,ok);source.addEventListener('error',no);fn();
        return ()=>{source.removeEventListener(event,ok);source.removeEventListener('error',no);};
      });
      const send=(type,options={})=>wait((ok,no)=>{
        job.worker.onmessage=({data})=>data.failed?no():ok(data);
        job.worker.onerror=e=>{e.preventDefault();no();};
        job.worker.postMessage({type,...options},options.image?[options.image]:[]);
        return ()=>{job.worker.onmessage=null;job.worker.onerror=null;};
      },type==='init'?45000:9000);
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
          const prefetch=t=>decode(t).catch(()=>null);
          for(let k=1;from+k/8<end-.002;k++){
            const t=from+k/8;
            // Decode at most one frame ahead. Inference, identity decisions
            // and repetition state advance strictly in capture order.
            const image=pending?await pending:await decode(t);
            if(!image)throw Error('decode');
            if(!alive()){image.close();throw Error('cancelled');}
            last=t;
            const answer=send('sample',{time:t,image});
            pending=t+1/8<end-.002?prefetch(t+1/8):null;
            let verdict;
            try{verdict=await answer;}
            catch(e){pending?.then(frame=>frame?.close());throw e;}
            if(!verdict.ok && pending){
              (await pending)?.close();pending=null;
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
        state('pick');title.textContent='哪一位是你？';
        const image=element('div','count-image');image.append(canvas);
        const confirm=button('count-confirm','是我，开始分析',()=>{
          if(picked!==null && active===job && panel.dataset.state==='pick')count(picked,from);
        });
        let picked=null;
        const boxes=[];
        function pick(index){
          picked=index;confirm.disabled=index===null;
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
        const hint=row.subjectHint;
        const matches=hint && Math.abs(row.subjectHintMs-from*1000)<=65 ? options.map((p,i)=>{
          const b=p.box;
          return p.selectable && Math.hypot(b.x+b.width/2-hint.x-hint.width/2,
            b.y+b.height/2-hint.y-hint.height/2)<.28*hint.height ? i : -1;
        }).filter(i=>i>=0):[];
        pick(matches.length===1?matches[0]:options.length===1?0:null);
        note.textContent=(picked===null?'点自己的编号。':matches.length?'已按开录位置预选，请核对绿框。':'确认绿框里是你。')+
          ' 从 '+clock(Math.round(from*1000))+' 开始，请确认还没开始第一次动作。';
        area.append(image,confirm);panel.scrollIntoView({block:'nearest'});
        job.pickTimeout=setTimeout(()=>{
          if(active===job && panel.dataset.state==='pick')reset('长时间未确认，选人画面已收起。');
        },60000);
      }
      state('loading');note.textContent='正在准备本机识别，首次需下载约 16 MB…';
      try{
        source.preload='auto';source.muted=true;source.playsInline=true;
        await media('loadeddata',()=>{source.src=video.currentSrc||video.src;});
        if(!Number.isFinite(source.duration))await media('seeked',()=>{source.currentTime=1e8;});
        const bounds=range.read();
        const from=bounds?bounds[0]/1000:0;
        end=bounds?Math.min(bounds[1]/1000,source.duration):source.duration;
        if(!Number.isFinite(end) || end-from>180.2 || end-from<.5){
          reset('选一段 0.5 秒到 3 分钟的录像再试。');return;
        }
        const scale=Math.min(1,720/Math.max(source.videoWidth,source.videoHeight));
        canvas.width=Math.round(source.videoWidth*scale);canvas.height=Math.round(source.videoHeight*scale);
        job.worker=new Worker('./review-worker.js');
        await send('init');
        const saved=row.subjectHintMs/1000;
        const attempts=[0,.25,.5,1,2,3,4,5,6,7,8].map(d=>from+d);
        if(row.subjectHint && saved>=from && saved<end-.5 && saved-from<=1)attempts.unshift(saved);
        for(const t of attempts){
          if(t>end-.5)continue;
          const {options}=await snapshot(t,'preview');
          if(options.some(p=>p.selectable)){choose(options,t);return;}
        }
        reset('起始画面没能分清人物。请选到身体清楚、还没下放的画面再试。');
      }catch{fail();}
    }
    return {reset};
  }
  return {supports,valid,mount,summary};
})();

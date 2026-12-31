'use strict';

// Keep the cue outside workout storage. A standalone preview forgets it when
// closed. A registered workout may reuse it across sets in the same tab.
const TrainingPhoto = (() => {
  const el=id=>document.getElementById(id);
  let retained, session;
  // A different recording, even on the same stream, cannot use this hint.
  // Never retain the photo, clothing, pose landmarks or a person index here.
  const openings=new WeakMap();
  function beginRecording(recorder,owner){
    if(owner && session?.owner===owner && session.input===recorder.stream)session.beginRecording(recorder);
  }
  function takeHint(recorder,owner){
    const result=openings.get(recorder);
    openings.delete(recorder);
    return owner && result?.owner===owner ? result : null;
  }
  function release() { retained=null; session?.close(); session=null; }
  function checkWorkout(id) {
    if((retained && id!==retained.owner) || (session?.owner && id!==session.owner))release();
  }
  function close() {
    session?.close();
    session=null;
  }
  function mount({video,input,owner,refresh,position,confirmed,confirmFrame,repeatAllowed,startTimed}) {
    close();
    const frame=el('camera-viewport'), row=el('training-photo'), layer=el('photo-overlay');
    const hint=el('photo-hint'), primary=el('photo-action'), other=el('photo-secondary');
    let generation=0,worker,loop,deadline,expiry,tick,still,chosen,previous;
    let mode='idle',recording=false,cue=null,requesting=false,previousTime=-1;
    const alive=()=>!document.hidden && video.isConnected && video.srcObject===input &&
      input.getVideoTracks()[0]?.readyState==='live' && !input.getVideoTracks()[0]?.muted;
    const verify=el('photo-verify'),timed=el('photo-timed');
    let place=null,waiting=null,preview=null,reacquire=null;
    let followed=false, confirmAgain=false, pendingStamp=-Infinity;
    let retry=null,lastSample=-Infinity,lastCount=0,opening=null,checking=null;
    // The default live tracker never borrows a lane from an earlier set.
    // Only the explicitly requested timer can check place, within a single hold.
    let anchor=null,approval=null,reviewing=false,resumedAt=-Infinity;
    let reserveTimer,spare;
    const busy=()=>['loading','counting','reading','confirm','waiting'].includes(mode);
    const status=text=>{if(hint.textContent!==text) hint.textContent=text;};
    // Keep a single local frame only while the previous inference is busy.
    // Never queue worker messages or assign an invented capture time.
    function discardSpare(){
      clearTimeout(reserveTimer);
      if(spare){spare.canvas.width=spare.canvas.height=0;spare=null;}
    }
    function capture(){
      const w=video.videoWidth,h=video.videoHeight,scale=Math.min(1,720/Math.max(w,h));
      const canvas=document.createElement('canvas');
      canvas.width=Math.round(w*scale);canvas.height=Math.round(h*scale);
      const stamp=performance.now(),clock=video.currentTime;
      canvas.getContext('2d',{alpha:false}).drawImage(video,0,0,canvas.width,canvas.height);
      return {canvas,stamp,clock,w,h};
    }
    function sameSet(coach){
      const current=recording && window.CoachVoice?.query();
      return current && current.token===coach.token && current.kind===coach.kind;
    }
    function reserve(coach,frame){
      reserveTimer=setTimeout(()=>{
        if(!requesting || !alive() || !sameSet(coach) || video.paused || video.readyState<2 ||
           video.videoWidth!==frame.w || video.videoHeight!==frame.h ||
           video.currentTime<=frame.clock || video.currentTime-frame.clock>.21)return;
        try{
          spare=capture();
          // Free the canvas even if the in-flight worker never answers.
          reserveTimer=setTimeout(discardSpare,185);
        }catch{discardSpare();}
      },Math.max(0,145-(performance.now()-frame.stamp)));
    }
    function clearPicture(){
      reacquire=null;discardPreview();discardSpare();
      if(still) { still.width=0; still.height=0; still=null; }
      chosen=null; previous=null; retry=null; lastSample=-Infinity; lastCount=0; opening=null; checking=null;
      layer.replaceChildren();
      frame.classList.remove('photo-freeze');
    }
    function stop(){
      generation++;reviewing=false;resumedAt=-Infinity;place=waiting=null;
      clearInterval(tick);clearTimeout(loop);clearTimeout(deadline);clearTimeout(expiry);
      worker?.terminate();worker=null;anchor=null;approval=null;
      clearPicture();cue=null;requesting=false;previousTime=-1;
      mode='idle';followed=false;confirmAgain=false;verify.hidden=true;
    }
    function buttons(){
      row.hidden=recording && mode==='idle';
      primary.hidden=recording || ['reading','loading','counting','waiting'].includes(mode);
      primary.disabled=mode==='confirm' && !chosen;
      primary.textContent=mode==='confirm'?'是我，锁定本人':mode==='tracking'?'重拍':'拍照锁定本人';
      other.hidden=mode==='idle' || recording;
      other.textContent=mode==='tracking'?'解除':mode==='waiting'?'取消开拍':'取消';
      row.dataset.mode=mode;
      if(mode!=='tracking')delete row.dataset.matched;
    }
    function reset(message='5 秒倒计时，拍到上衣和膝盖。仅本机比对，不存照片。'){
      stop();
      if(owner && retained?.owner===owner)retained=null;
      status(message);buttons();refresh();
    }
    function fail(){
      reset('本次未能打开选人功能，仍可按原来的方式录像。请检查网络或换用较新的浏览器。');
    }
    function fits(box){
      const w=video.videoWidth,h=video.videoHeight;
      const scale=Math.max(frame.clientWidth/w,frame.clientHeight/h);
      const x=(frame.clientWidth-w*scale)/2+box.x*w*scale;
      const y=(frame.clientHeight-h*scale)/2+box.y*h*scale;
      const width=box.width*w*scale,height=box.height*h*scale;
      if(!(width>8 && height>8) || x+width<20 || y+height<20 ||
         x>frame.clientWidth-20 || y>frame.clientHeight-20)return null;
      return {left:x+'px',top:y+'px',width:width+'px',height:height+'px'};
    }
    // One request at a time. A quarter-second between observations on a
    // typical device keeps a standing-up motion inside the continuity gate.
    function next(delay=205){
      clearTimeout(loop);
      if(!reviewing)loop=setTimeout(()=>sample(false),delay);
    }
    function countdown(){
      mode='counting';buttons();
      status('站在训练的位置，让肩膀到膝盖都入镜。');
      const label=document.createElement('b');
      label.className='photo-clock';layer.replaceChildren(label);
      const until=performance.now()+5000;
      const step=()=>{
        if(!alive()){reset('画面中断，请重新拍照。');return;}
        const left=Math.ceil((until-performance.now())/1000);
        if(left>0){label.textContent=String(left);return;}
        clearInterval(tick);layer.replaceChildren();sample(true);
      };
      tick=setInterval(step,100);step();
    }
    function choose(options,solo,key){
      if(key && solo && options.length===1 && options[0].cue){
        place={key,box:options[0].box,w:video.videoWidth,h:video.videoHeight,track:input.getVideoTracks()[0]};
      }
      clearTimeout(expiry);
      mode='confirm';
      const entries=options.map(o=>({...o,style:fits(o.box)})).filter(o=>o.style);
      const usable=entries.filter(o=>o.cue);
      if(!usable.length){
        reset(options.length>1?'画面里的人靠得太近或穿着相似。请错开再拍。':'请让肩膀和膝盖都入镜。上衣和裤子颜色分明时更容易辨认。');
        return;
      }
      const pick=(entry,button)=>{
        chosen=entry.cue;anchor=entry.box;
        layer.querySelectorAll('button').forEach(b=>b.setAttribute('aria-pressed',String(b===button)));
        status('绿框里是你吗？确认后按这身衣服找你。');
        buttons();
      };
      // A solo outline only shows who will be locked. Never infer "solo"
      // just because a bystander falls outside the visible camera crop.
      if(solo && options.length===1){
        const marker=document.createElement('i');
        marker.className='photo-person photo-solo';
        marker.setAttribute('aria-hidden','true');
        Object.assign(marker.style,entries[0].style);
        layer.append(marker);
        pick(entries[0],null);
      }else entries.forEach((entry,i)=>{
        const button=document.createElement('button');
        button.className='photo-person';Object.assign(button.style,entry.style);
        button.type='button';button.textContent=String(i+1);
        button.setAttribute('aria-label','照片中第 '+(i+1)+' 人');
        button.disabled=!entry.cue;
        button.onclick=e=>{e.stopPropagation();if(mode==='confirm' && entry.cue)pick(entry,button);};
        layer.append(button);
      });
      if(!chosen)status('点一下照片里自己的编号。');
      buttons();refresh();
      // Never leave an abandoned reference photo on screen.
      expiry=setTimeout(()=>reset('确认已超时，照片已清除。'),45000);
    }
    // This opt-in shutter never follows a walking person. Only an explicit tap
    // and three fresh solo observations back in the selected lane can fire it.
    function available(){
      if(!timed || !place || !owner || recording || reviewing || !alive() ||
         place.key!==position() || place.track!==input.getVideoTracks()[0] ||
         place.w!==video.videoWidth || place.h!==video.videoHeight)return false;
      if(mode==='confirm')return !!chosen;
      return mode==='tracking' && retained?.owner===owner && retained.cue===cue && !approval &&
        (place.firstLock===retained.lock || repeatAllowed());
    }
    const combined='是我，已入镜 · 5 秒后录';
    function timerButton(){
      if(!timed)return;
      timed.hidden=!available();
      if(mode==='confirm'){
        const action=timed.hidden?'是我，锁定本人':'只锁定，稍后拍';
        if(primary.textContent!==action)primary.textContent=action;
      }
      const first=mode==='confirm', needsFrame=!timed.hidden && !confirmed();
      const retryReady=!timed.hidden && !first && !needsFrame && !!place?.firstLock;
      if(row.classList.contains('timed-retry')!==retryReady){
        row.classList.toggle('timed-retry',retryReady);
        if(mode==='tracking' && row.dataset.matched==='check')recheck();
      }
      if(first && chosen && place){
        status(timed.hidden?'机位有变化。先锁定本人，等画面稳定再录。':
          needsFrame?'绿框里是你吗？试做时全程都在画面内，再确认开录。':
          '绿框里是你吗？确认后按这身衣服找你。');
      }
      if(timed.hidden)return;
      timed.disabled=needsFrame && !first;
      const label=first?(needsFrame?combined:'是我，5 秒后录'):'延时 5 秒';
      if(timed.textContent!==label)timed.textContent=label;
    }
    function validShot(shot){
      const now=performance.now();
      return shot===waiting && place && !recording && !reviewing && alive() && confirmed() &&
        retained?.lock===shot.lock && retained.owner===owner && retained.cue===cue &&
        place.key===position() && place.track===input.getVideoTracks()[0] &&
        place.track.enabled!==false && !video.paused && video.readyState>=2 &&
        video.videoWidth===place.w && video.videoHeight===place.h &&
        video.currentTime>=shot.clock && now<shot.until && now-shot.tick<750;
    }
    function cancelShot(text){
      if(!waiting)return;
      if(text && place)place.firstLock=null;
      clearInterval(tick);waiting=null;
      // An interrupted countdown must not turn an old lane into a live match.
      confirmAgain=true;anchor=null;followed=false;
      track();status(text || '已取消延时开拍。');
    }
    // A slow pose alone cannot open the shutter. While the worker is busy,
    // compare live frames across the entire field, including bystanders.
    // Retain one local thumbnail for this request only. Never backdate
    // a live check or extend the lifetime of a pose for coaching/review.
    function watchScene(shot,frame){
      try{
        const patch=document.createElement('canvas');
        patch.width=patch.height=96;
        const ctx=patch.getContext('2d',{willReadFrequently:true,alpha:false});
        ctx.imageSmoothingQuality='medium';
        const pixels=source=>{
          ctx.drawImage(source,0,0,96,96);
          return ctx.getImageData(0,0,96,96).data;
        };
        shot.scene={pixels,base:pixels(video),stamp:frame.stamp,
          clock:frame.clock,at:frame.stamp,seen:0};
      }catch{shot.scene=null;}
    }
    function checkScene(shot){
      const s=shot.scene;
      if(!s)return;
      const now=performance.now(),clock=video.currentTime;
      if(now-s.stamp>=(shot.preview?1050:900) || clock<s.clock){shot.scene=null;return;}
      if(now-s.at>=370){
        if(!shot.preview){shot.scene=null;return;}
        s.gap=true;
      }
      if(shot.preview){
        const frames=displayedFrames();
        if(frames===null || frames<s.frames){shot.scene=null;return;}
        if(frames===s.frames || clock===s.clock)return;
        s.frames=frames;
      }
      if(clock===s.clock)return;
      try{
        const live=s.pixels(video);
        let total=0;
        for(let i=0;i<live.length;i+=4){
          const d=Math.max(Math.abs(live[i]-s.base[i]),Math.abs(live[i+1]-s.base[i+1]),
            Math.abs(live[i+2]-s.base[i+2]));
          if(d>32){shot.scene=null;return;}
          total+=d;
        }
        if(total>96*96*5){shot.scene=null;return;}
        s.clock=clock;s.at=now;s.seen++;
      }catch{shot.scene=null;}
    }
    // A late match alone must not turn a preview green. While a stationary
    // lifter waits for the first set, compare the whole camera view with the
    // sampled scene. This never grants shutter, audio or recorded-frame proof.
    function displayedFrames(){
      try{
        const q=video.getVideoPlaybackQuality?.();
        const n=q ? q.totalVideoFrames-(q.droppedVideoFrames||0) : video.webkitDecodedFrameCount;
        return Number.isSafeInteger(n) && n>0 ? n : null;
      }catch{return null;}
    }
    function discardPreview(){
      if(!preview)return;
      clearTimeout(preview.timer);preview.scene=null;preview=null;
    }
    function firstPreview(){
      return mode==='tracking' && !waiting && !approval && !retry && !confirmAgain &&
        (anchor || followed) && place?.firstLock && place.firstLock===retained?.lock &&
        available() && place.track.enabled!==false && !video.paused && video.readyState>=2;
    }
    function observePreview(frame){
      if(!firstPreview() || video.currentTime!==frame.clock)return;
      const frames=displayedFrames();
      if(frames===null)return;
      const proof={preview:true,lock:place.firstLock};
      watchScene(proof,frame);
      if(!proof.scene)return;
      proof.scene.frames=frames;
      preview=proof;
      const poll=()=>{
        if(preview!==proof)return;
        if(!firstPreview() || place.firstLock!==proof.lock){discardPreview();return;}
        checkScene(proof);
        if(!proof.scene){discardPreview();return;}
        proof.timer=setTimeout(poll,90);
      };
      proof.timer=setTimeout(poll,200);
    }
    function previewDecision(data,stamp,age){
      if(!preview || age<900 || age>=1050 || !firstPreview() ||
         place.firstLock!==preview.lock || !data.solo || data.count!==1 || data.crowded ||
         data.retry || !continuous(place.box,data.match) ||
         !Number.isFinite(data.inferenceMs) || data.inferenceMs>age+2 ||
         age-data.inferenceMs>=150)return false;
      checkScene(preview);
      const s=preview.scene,now=performance.now();
      if(!s || s.stamp!==stamp || now-stamp>=1050)return false;
      if(!s.gap && s.seen>=4 && now-s.at<120)return 'steady';
      // The very first inference can finish while a busy decoder is dropping
      // frames. It may veto the lock, but must not count as either live match.
      if(anchor && !previous && !followed && lastSample===-Infinity && !reacquire &&
         s.seen>0 && now-s.at<370)return 'resample';
      return false;
    }
    function freshAfterDiscard(data,stamp,clock,age){
      const r=reacquire,frames=displayedFrames();
      if(!firstPreview() || !preview || preview.lock!==r.lock || !preview.scene ||
         age>=900 || stamp<=r.at || clock<=r.clock || !(frames>r.frames) ||
         !Number.isFinite(data.inferenceMs) || data.inferenceMs>age+2 || age-data.inferenceMs>=150 ||
         !data.solo || data.count!==1 || data.retry || data.crowded ||
         !continuous(place.box,data.match) || !fits(data.match) ||
         (previous && !continuous(previous,data.match)))return false;
      checkScene(preview);
      if(!preview.scene || preview.scene.gap)return false;
      if(previous)reacquire=null;
      else {r.at=stamp;r.clock=video.currentTime;r.frames=frames;}
      return true;
    }
    function arm(){
      if(!available() || timed.hidden || timed.disabled)return;
      // Only the explicitly labelled first-shot action can confirm framing.
      // A normal timer tap (including a second set) cannot restore consent.
      if(!confirmed() && (mode!=='confirm' || timed.textContent!==combined ||
          !confirmFrame(place.key) || !confirmed()))return;
      if(mode==='confirm')acceptPhoto();
      clearTimeout(expiry);clearTimeout(loop);clearPicture();
      anchor=null;approval=null;confirmAgain=true;followed=false;
      verify.hidden=true;mode='waiting';buttons();
      const now=performance.now(),label=document.createElement('b');
      label.className='photo-clock';layer.replaceChildren(label);
      const shot=waiting={lock:retained.lock,clock:video.currentTime,after:now+5000,
        until:now+8500,tick:now,clean:0,stamp:0,box:null};
      const update=()=>{
        if(shot!==waiting)return;
        if(!validShot(shot)){
          cancelShot('未开拍，请核对机位和本人位置。');return;
        }
        if(shot.scene)checkScene(shot);
        shot.tick=performance.now();
        const left=Math.ceil((shot.after-shot.tick)/1000);
        label.textContent=left>0?String(left):'…';
        status(left>0?'回到照片里的位置站稳，确认是你才开录。':'正在核对本人，还没开录。');
      };
      tick=setInterval(update,75);update();refresh();
      if(!requesting)next(0);
    }
    function checkReturn(data,stamp,clock){
      const shot=waiting,now=performance.now();
      const crowded=data.count>1 || data.crowded;
      if(!validShot(shot) || crowded){
        cancelShot(crowded?'有其他人入画，已取消开拍。':'未开拍，请核对机位和本人位置。');return;
      }
      if(stamp<shot.after){next(Math.max(0,Math.min(100,shot.after-now)));return;}
      // Distinguish genuinely slow inference from a queued/stale message.
      // Three new camera frames must also match the model input, including
      // a fresh frame at the point of use. No match survives a changed scene.
      const age=now-stamp;
      if(shot.scene)checkScene(shot);
      const scene=shot.scene;
      shot.scene=null;
      const steady=scene && scene.stamp===stamp && scene.seen>=3 && now-scene.at<120 &&
        age<900 && Number.isFinite(data.inferenceMs) && data.inferenceMs<=age+2 &&
        age-data.inferenceMs<150;
      // A fresh, independently checked scene is useful even when the
      // detector finishes just inside the ordinary 370 ms window.
      const checked=steady ? scene.at : age<370 ? stamp : null;
      if(age>=250)shot.slow=true;
      const box=data.match;
      if(!data.solo || data.count!==1 || data.retry || !box || !fits(box) ||
         !continuous(place.box,box) || checked===null || clock<=shot.clock ||
         clock>video.currentTime || stamp<=shot.stamp){
        shot.clean=0;next(100);return;
      }
      const consecutive=shot.clean && stamp-shot.checked<=370 && stamp-shot.reply<=370 && continuous(shot.box,box);
      shot.clean=consecutive?shot.clean+1:1;
      const prior=shot.box;shot.box=box;shot.reply=now;shot.checked=checked;shot.stamp=stamp;shot.clock=clock;
      // Space samples by capture time. Adding a fixed 110 ms after a
      // 300 ms reply would break every pair of otherwise fresh samples.
      if(shot.clean<3){next(Math.max(16,Math.min(110,170-age)));return;}
      clearInterval(tick);layer.replaceChildren();
      mode='tracking';buttons();previous=prior;confirmAgain=false;
      highlight(box,1,null,stamp,clock,false);
      startTimed(()=>validShot(shot) && performance.now()-checked<370 && row.dataset.matched==='yes');
      if(!recording){cancelShot('未开拍，请检查取景。');return;}
      waiting=null;
    }
    if(timed)timed.onclick=arm;
    function recheck(){
      verify.hidden=recording || !!approval;
      status(recording?'录像继续，先练完这组。停录后再核对黄框。':
        approval?'正在重新确认位置…':
        row.classList.contains('timed-retry')?'点「延时 5 秒」，回到原位后自动核对本人。':
        followed?'跟踪中断过。请确认黄框里是你，再继续跟随。':'请看实时画面，确认黄框里是你。');
    }
    // A tentative observation can only remove a box. A second unclear
    // sample, a stale result, an empty frame or an extra person ends the
    // attempt. Never extend a retry deadline with later evidence.
    function adjacent(a,b){
      if(!a || !b)return false;
      const dx=a.x+a.width/2-b.x-b.width/2,dy=a.y+a.height/2-b.y-b.height/2;
      // A squat can move rapidly downwards. Do not allow the same distance
      // sideways into the next lane, even with a tall upright torso.
      const lateral=Math.min(.65*Math.min(a.width,b.width),.065*Math.max(1,video.videoHeight/video.videoWidth));
      return Math.abs(dx)<lateral && Math.hypot(dx,dy)<Math.max(.055,.55*Math.min(a.height,b.height));
    }
    function continuous(a,b){
      if(!adjacent(a,b))return false;
      const ratio=(u,v)=>Math.min(u,v)/Math.max(u,v);
      return Math.abs(a.x+a.width/2-b.x-b.width/2)<Math.min(.05,.35*Math.min(a.width,b.width)) &&
        ratio(a.height,b.height)>.72 && ratio(a.width,b.width)>.58;
    }
    // Slow devices may finish inference too late for live tracking.
    // Check two recorded-stream frames independently of live tracking.
    // A delayed reply may supply a hint but cannot restore a live lock.
    // Only the original in-memory hint can qualify for direct analysis.
    function verifyFirstSecond(recorder,start,box){
      const token=generation, width=video.videoWidth, height=video.videoHeight;
      const delayed=waiting?.slow && waiting.lock===retained?.lock;
      const check=checking={recorder,start,uncertain:false};
      let last=video.currentTime;
      const valid=()=>token===generation && alive() && recorder.state==='recording' &&
        recorder.stream===input && video.videoWidth===width && video.videoHeight===height &&
        !video.paused && video.readyState>=2 && checking===check;
      function capture(){
        const ms=Math.round(performance.now()-start);
        if(!valid() || ms<=0 || ms>1000 || video.currentTime<=last)return null;
        last=video.currentTime;
        const canvas=document.createElement('canvas'), ratio=Math.min(1,720/Math.max(width,height));
        canvas.width=Math.round(width*ratio);canvas.height=Math.round(height*ratio);
        canvas.getContext('2d',{alpha:false}).drawImage(video,0,0,canvas.width,canvas.height);
        return {ms,image:createImageBitmap(canvas).catch(()=>null)};
      }
      // A slow timer starts with an idle worker. Use three recorded frames
      // instead of queuing competing previews in that first second. These
      // checks can qualify this clip, never relight an expired live box.
      const lock=retained?.lock;
      async function compare(a,b,c=null){
        const first=await a?.image, second=await b?.image;
        const third=await c?.image;
        if(!valid() || !first || !second || b.ms-a.ms<120 ||
           (delayed && (!third || a.ms>300 || c.ms-b.ms<150 || c.ms<750))){
          first?.close();second?.close();third?.close();return;
        }
        const {port1,port2}=new MessageChannel();
        const deadline=setTimeout(()=>port1.close(),4000);
        port1.onmessage=({data})=>{
          clearTimeout(deadline);port1.close();
          if(!valid() || !data || !continuous(box,data.first) || !continuous(data.first,data.second) ||
             (delayed && (retained?.lock!==lock || !continuous(data.second,data.third) ||
               !continuous(box,data.third) || performance.now()-start>4800)))return;
          const {x,y,width,height}=data.first;
          if(!openings.has(recorder))openings.set(recorder,{owner,subjectHint:{x,y,width,height},subjectHintMs:a.ms});
          const hint=openings.get(recorder);
          const live=lastCount===1 && !confirmAgain && !retry && row.dataset.matched==='yes';
          if(!check.uncertain && (delayed || live) &&
             continuous(hint.subjectHint,data.first) && continuous(hint.subjectHint,data.second))retained?.verified.add(hint);
        };
        const frames=delayed?[first,second,third]:[first,second];
        worker.postMessage({opening:frames,check:cue},[...frames,port2]);
      }
      let first,second;
      setTimeout(()=>{try{first=capture();}catch{}},110);
      setTimeout(()=>{
        try{if(first)second=capture();}catch{}
        if(!delayed)compare(first,second).catch(()=>{});
      },465);
      if(delayed)setTimeout(()=>{
        let third;
        try{if(second)third=capture();}catch{}
        compare(first,second,third).catch(()=>{});
      },805);
    }
    function beginRecording(recorder){
      // From this point on, only a verified saved clip can unlock repeat shots.
      if(place)place.firstLock=null;
      const start=performance.now();
      opening=null;
      if(recording || recorder.state!=='recording' || !alive() || mode!=='tracking' ||
         !followed || confirmAgain || retry || row.dataset.matched!=='yes' || !previous ||
         video.paused || video.readyState<2)return;
      // A preview may already have been sampled when recording starts.
      // If the last result expired, require that exact outstanding preview
      // to pass every check before accepting a separate, post-start frame.
      const refresh=start-lastSample>370;
      if(lastCount===1 && typeof MessageChannel==='function' && typeof recorder.addEventListener==='function'){
        // Only the recorded stream is eligible, never a stale preview.
        verifyFirstSecond(recorder,start,previous);
        if(waiting?.slow){next(1020);return;}
      }
      if(refresh && (!requesting || pendingStamp<=lastSample || start-pendingStamp>370))return;
      opening={recorder,start,box:previous,count:lastCount,time:video.currentTime,
        refresh:refresh?pendingStamp:null,
        width:video.videoWidth,height:video.videoHeight};
      // Recheck a fresh camera frame just after the recorder starts. When a
      // preview is in flight its reply will schedule this check instead.
      if(!requesting)next(65);
    }
    function noteOpening(match,count,stamp,now){
      if(!opening)return;
      const {recorder,start,box,time,width,height}=opening;
      if(!recording || recorder.state!=='recording' || row.dataset.matched!=='yes' ||
         confirmAgain || retry || now-start>1000 || now-stamp>370 ||
         count!==opening.count || video.videoWidth!==width || video.videoHeight!==height ||
         !continuous(box,match)){
        opening=null;return;
      }
      if(opening.refresh!==null){
        if(stamp!==opening.refresh || stamp>start){opening=null;return;}
        opening.refresh=null;
        opening.box=match;
        return;
      }
      // An in-flight preview from before start is never an opening frame.
      if(stamp<=start || previousTime<=time)return;
      const {x,y,width:w,height:h}=match;
      if(!openings.has(recorder))openings.set(recorder,{owner,subjectHint:{x,y,width:w,height:h},subjectHintMs:Math.round(stamp-start)});
      opening=null;
    }
    // A tap and the box on screen have different start times. Erase the
    // overlay on schedule. Never let a pending tap keep a stale box alive.
    function expireBox(){
      reacquire=null;discardPreview();
      layer.replaceChildren();previous=null;retry=null;opening=null;row.dataset.matched='no';verify.hidden=true;
      if(followed || anchor)confirmAgain=true;
      anchor=null;
      if(approval?.count===1 && requesting && !reviewing && !recording && alive()){
        const remaining=1050-(performance.now()-(approval.checkedAt??approval.since));
        if(remaining>0){
          status('正在用新画面确认，请保持位置。');
          expiry=setTimeout(expireBox,remaining);
          return;
        }
      }
      approval=null;
      status('画面不清楚，已暂停跟随。');
      if(recording)window.CoachVoice?.feedback(null,false);
    }
    function sameCamera(a,clock){
      return !video.paused && video.readyState>=2 && video.videoWidth===a.w &&
        video.videoHeight===a.h && video.currentTime>=clock && video.currentTime>=a.clock;
    }
    // A slow result can reject the request, never supply the confirmation.
    // Retry at most once. Both captures still have to fit the tap window.
    function refreshApproval(data,stamp,clock){
      const a=approval,now=performance.now();
      if(!a || a.retried || recording || reviewing || !confirmAgain ||
         a.count!==1 || data.count!==1 || !data.match || data.retry ||
         !fits(data.match) || !continuous(a.box,data.match) || !sameCamera(a,clock) ||
         now-a.since>=1050 || (a.pending!==stamp &&
           (a.pending!==null || stamp<a.since || clock<=a.clock)))return false;
      clearTimeout(expiry);
      layer.replaceChildren();previous=null;lastCount=0;lastSample=-Infinity;
      row.dataset.matched='no';verify.hidden=true;
      status('正在用新画面确认，请保持位置。');
      approval={...a,checkedAt:now,pending:null,retried:true,clock:Math.max(a.clock,clock)};
      expiry=setTimeout(expireBox,1050);
      next(0);
      return true;
    }
    function highlight(match,count,uncertain,stamp,clock,returning){
      clearTimeout(expiry);
      const wasGreen=row.dataset.matched==='yes', now=performance.now();
      const recent=stamp>lastSample && stamp-lastSample<=370 && now-stamp<175;
      const solo=lastCount===1;
      lastSample=stamp;lastCount=count;
      layer.replaceChildren();
      const a=previous;previous=match;
      const position=match && fits(match);
      // If the old overlay expired, only the originally tapped box can
      // anchor this fresh result. Never use the late detector's position.
      const near=position && adjacent(a??approval?.box,match);
      // Comparing two live boxes with one another is insufficient. A similar
      // outfit could have appeared elsewhere while the still was on screen.
      if(anchor && (!position || !continuous(anchor,match))){
        anchor=null;confirmAgain=true;
      }
      if(approval){
        const a=approval;
        // A pre-tap request can veto confirmation, never grant it. A
        // matching solo result hands off once to a fresh camera frame.
        // Do not charge two separate inferences to the same reply timer.
        if(!near || recording || count!==a.count || !continuous(a.box,match) ||
           !sameCamera(a,clock) || stamp-a.since>1050 || now-(a.checkedAt??a.since)>1050){
          approval=null;
        }else if(a.pending===stamp){
          a.pending=null;
          if(count===1)a.checkedAt=now;
        }else{
          if(stamp>=a.since && clock>a.clock && a.pending===null)confirmAgain=false;
          approval=null;
        }
      }
      let defer=false;
      if(retry){
        if(!confirmAgain && recent && now-retry.since<=420 && count===1 && position &&
           continuous(retry.box,match)){
          if(!retry.first){ retry.first=true;retry.box=match;defer=true; }
          else retry=null;
        }else{retry=null;confirmAgain=true;}
      }else if(wasGreen && followed && !confirmAgain && recent && solo && !match &&
              uncertain && fits(uncertain) && continuous(a,uncertain)){
        retry={box:uncertain,since:stamp,first:false};defer=true;
      }
      row.dataset.matched=near && !defer?(confirmAgain?'check':'yes'):'no';
      if(!defer && !near && (followed || (count>1 && !match)))confirmAgain=true;
      verify.hidden=true;
      if(defer){
        status(recording?'正在核对位置，录像继续。':'正在核对位置…');
      }else if(near){
        const box=document.createElement('i');
        box.className='photo-follow'+(confirmAgain?' photo-check':'');Object.assign(box.style,position);
        layer.append(box);
        if(confirmAgain){
          recheck();
        }else{
          followed=true;anchor=null;
          status(owner && !recording?'绿框随原片保存，旁人也会入镜。':
            '原片也会拍到旁人。');
        }
      }else{
        status(recording?'已暂停跟随，录像继续。先练完这组。':
          count>1?'暂时分不清，请和旁人站开一些。':'正在找你，请让上衣和大腿露出来。');
      }
      // This proof selects the opening only. ReviewTracking checks every
      // subsequent sample and stops on ambiguous crossings.
      if(checking && stamp<=checking.start+1000 && (count!==1 || !near || defer || confirmAgain)){
        checking.uncertain=true;
        retained?.verified.delete(openings.get(checking.recorder));
      }
      noteOpening(match,count,stamp,now);
      expiry=setTimeout(expireBox,defer?420:1050);
      // Keep a slow inference from adding another full pause before the
      // next preview. Only one worker request may be in flight.
      const coaching=recording && window.CoachVoice?.query();
      const gap=coaching?Math.max(12,(returning ? 98 : 128)-(now-stamp)):Math.min(205,Math.max(65,315-(now-stamp)));
      next(approval?16:defer?48:opening?65:gap);
    }
    async function sample(freeze,buffered=null,refresh=null){
      if(!alive()){reset('画面中断，请重新拍照。');return;}
      if(requesting || reviewing || !worker)return;
      if(approval && (!sameCamera(approval,approval.clock) || performance.now()-approval.since>1050)){
        approval=null;
        if(row.dataset.matched==='check')recheck();
      }
      if(reacquire && (video.currentTime<=reacquire.clock || !(displayedFrames()>reacquire.frames))){
        next(24);return;
      }
      if(video.readyState<2 || video.paused || !video.videoWidth || video.currentTime===previousTime ||
         (approval && video.currentTime===approval.clock)){
        if(freeze)reset('没拍到新画面，请等镜头恢复后重拍。');
        else next(waiting?24:approval?32:opening?65:recording && window.CoachVoice?.query()?32:205);
        return;
      }
      const token=generation;
      requesting=true;
      try{
        const key=freeze && position?.();
        const frameData=buffered || capture();
        const {canvas:snapshot,stamp,clock}=frameData;
        previousTime=clock;pendingStamp=stamp;
        if(freeze){
          mode='reading';buttons();
          still=snapshot;
          frame.classList.add('photo-freeze');layer.replaceChildren(still);
          status('正在照片里找人…');
        }
        const timedSample=!freeze && waiting && stamp>=waiting.after;
        if(timedSample)watchScene(waiting,frameData);
        else if(!freeze && !buffered && !refresh)observePreview(frameData);
        const image=await createImageBitmap(snapshot);
        if(!freeze){snapshot.width=0;snapshot.height=0;}
        if(token!==generation || !alive()){image.close();return;}
        deadline=setTimeout(fail,12000);
        worker.onmessage=({data})=>{
          if(token!==generation || !alive())return;
          clearTimeout(deadline);requesting=false;
          const elapsed=performance.now()-stamp;
          const rejected=reacquire && !freshAfterDiscard(data,stamp,clock,elapsed);
          if(rejected)reacquire=null;
          const decision=!data.failed && !rejected && previewDecision(data,stamp,elapsed);
          const stable=decision==='steady';
          if(decision==='resample'){
            reacquire={lock:preview.lock,at:stamp,clock:video.currentTime,frames:displayedFrames()};
            lastSample=stamp;
            discardPreview();
            row.dataset.matched='no';
            status('请站稳，正在用新画面核对本人。');
            expiry=setTimeout(expireBox,1050);
            next(16);return;
          }
          discardPreview();
          if(data.failed){fail();return;}
          if(!freeze && (reviewing || stamp<=resumedAt)){next(0);return;}
          if(place?.firstLock && (data.count>1 || data.crowded)){
            place.firstLock=null;timerButton();
          }
          if(freeze) choose(data.options,data.solo,key);
          else if(waiting)checkReturn(data,stamp,clock);
          else {
            const age=performance.now()-stamp;
            if(data.refresh && canRefresh && sameSet(coach) && age<160 &&
               row.dataset.matched==='yes' && !confirmAgain && !retry && !video.paused &&
               video.readyState>=2 && video.currentTime>clock &&
               video.videoWidth===frameData.w && video.videoHeight===frameData.h){
              discardSpare();
              layer.replaceChildren();row.dataset.matched='no';
              window.CoachVoice?.feedback(null,false);
              status('正在核对位置，录像继续。');
              sample(false,null,coach);
              return;
            }
            if(refresh && (!sameSet(refresh) || age>=175 || confirmAgain || data.count!==1 ||
                video.paused || video.readyState<2 || video.currentTime<clock ||
                video.videoWidth!==frameData.w || video.videoHeight!==frameData.h)){
              expireBox();next(65);return;
            }
            if(age>=900 && refreshApproval(data,stamp,clock))return;
            highlight(!rejected && (age<900 || stable)?data.match:null,data.count,data.retry,stamp,clock,data.returning);
            // The camera has already advanced during this inference. Keep
            // the original expiry; do not charge another idle interval.
            if(stable)next(0);
            else if(age>=900 && data.solo && data.match && !recording && !approval &&
                    row.dataset.matched==='no')status('画面有延迟，请站稳片刻，等新画面再核对。');
            const locked=age<370 && data.count===1 && row.dataset.matched==='yes' && !retry && !confirmAgain;
            if(recording)window.CoachVoice?.feedback(data.coach,locked);
            // Trust the pending frame only after confirming its predecessor.
            // A slow device must skip stale work rather than replay a queue.
            if(spare && coach && locked && sameSet(coach) && age>=175 && !video.paused &&
               video.readyState>=2 && video.currentTime>=spare.clock &&
               video.currentTime-spare.clock<=.185 && performance.now()-spare.stamp<=185 &&
               video.videoWidth===spare.w && video.videoHeight===spare.h){
              const ready=spare;
              spare=null;
              clearTimeout(loop);clearTimeout(reserveTimer);
              sample(false,ready);
            }else discardSpare();
          }
        };
        const allowRetry=!freeze && row.dataset.matched==='yes' && !confirmAgain && lastCount===1 && stamp-lastSample<=370;
        const coach=refresh || (recording && !freeze && !confirmAgain && !retry && row.dataset.matched==='yes' ?
          window.CoachVoice?.query() : null);
        const canRefresh=!!(allowRetry && coach?.kind==='squat' && !opening &&
          (!checking || stamp>checking.start+1000));
        worker.postMessage({image,timed:!!timedSample,verifyPreview:!!preview,check:freeze?null:cue,allowRetry,coach,clock,canRefresh,refresh:!!refresh},[image]);
        if(coach && allowRetry)reserve(coach,frameData);
      }catch{if(token===generation)fail();}
    }
    function prepare(saved){
      stop();
      if(!alive())return;
      mode='loading';buttons();refresh();
      status('正在打开本机识别，首次需下载约 16 MB。');
      // On small phones a tap below the preview can leave the face and
      // shoulders out of view. Keep the whole selection area on screen.
      if(!saved)frame.scrollIntoView({block:'nearest',inline:'nearest'});
      const token=generation;
      try{
        if(!globalThis.OffscreenCanvas || !globalThis.createImageBitmap)throw Error();
        worker=new Worker('./photo-worker.js');
        worker.onerror=e=>{e.preventDefault();if(generation===token)fail();};
        deadline=setTimeout(fail,40000);
        worker.onmessage=({data})=>{
          if(token!==generation || !alive())return;
          clearTimeout(deadline);
          if(!data.ready){fail();return;}
          if(saved){cue=saved;confirmAgain=true;track();}else countdown();
        };
        worker.postMessage({});
      }catch{fail();}
    }
    function track(){
      clearTimeout(expiry);clearPicture();
      mode='tracking';buttons();refresh();
      status('正在找你，确认绿框后再开练。');
      next(0);
    }
    verify.onclick=()=>{
      if(recording || !alive() || mode!=='tracking' || !confirmAgain || verify.hidden)return;
      if(!previous || row.dataset.matched!=='check')return;
      if(reviewing || video.paused || video.readyState<2)return;
      approval={box:previous,count:lastCount,since:performance.now(),clock:video.currentTime,
        w:video.videoWidth,h:video.videoHeight,pending:requesting?pendingStamp:null};
      if(!requesting)next(16);
      verify.hidden=true;
      status('正在重新确认位置…');
    };
    function acceptPhoto(){
        cue=chosen;
        // Only this specific lock may authorize skipping the person picker.
        // Unlock, retake and workout changes discard the set, including proof
        // already attached to a saved clip. Closing the preview keeps it.
        if(owner)retained={owner,cue,lock:Symbol(),verified:new WeakSet()};
        // A solo lock is still good after "lock only" or an explicit cancel.
        // A new tap always starts a full countdown and fresh identity checks.
        if(owner && place && place.key===position())place.firstLock=retained.lock;
    }
    primary.onclick=()=>{
      if(!alive() || recording)return;
      if(mode==='confirm' && chosen && !primary.disabled){
        acceptPhoto();track();
      }else if(mode==='idle' || mode==='tracking'){
        retained=null;prepare();
      }
    };
    other.onclick=()=>{
      if(recording)return;
      if(waiting){cancelShot();return;}
      reset();
    };
    status(owner?'倒计时 5 秒，本次训练拍一次。仅本机比对，不存照片。':'5 秒倒计时。只在本机比对，关相机即清除。');
    buttons();
    function review(value){
      if(value===reviewing || mode!=='tracking' || recording)return;
      reviewing=value;
      if(value){
        // The review worker owns inference while its dialog covers the camera.
        // A pending preview must never colour the first box after it closes.
        const certain=followed && !confirmAgain && !retry && !approval && lastCount===1 &&
          row.dataset.matched==='yes' && previous && performance.now()-lastSample<=370;
        anchor=certain?previous:null;
        confirmAgain=!certain;
        followed=false;approval=null;
        clearTimeout(expiry);clearTimeout(loop);clearPicture();
        row.dataset.matched='no';verify.hidden=true;
        status('看完这一组后，重新核对画面。');
      }else{
        resumedAt=performance.now();
        previousTime=video.currentTime;
        status('正在核对位置…');
        next(16);
      }
    }
    session={input,owner,video,busy,beginRecording,review,timerButton,close(){
      if(timed){timed.onclick=null;timed.hidden=true;}
      stop();row.hidden=true;primary.onclick=null;other.onclick=null;verify.onclick=null;status('');
    },record(value){
      if(recording===value)return;
      if(!value){opening=null;checking=null;}
      else approval=null;
      if(reacquire)expireBox();
      discardPreview();discardSpare();
      recording=value;buttons();
      if(confirmAgain && row.dataset.matched==='check')recheck();
    }};
    if(owner && retained?.owner===owner)prepare(retained.cue);
  }
  function sync(options){
    if(session && (session.video!==options.video || session.input!==options.input ||
       session.owner!==options.owner || !options.active))close();
    if(!session && options.active && !options.recording && options.video.readyState>=2)mount(options);
    session?.record(options.recording);
    session?.review(!!options.reviewing);
    session?.timerButton();
  }
  window.addEventListener('pagehide',release);
  document.addEventListener('visibilitychange',()=>{if(document.hidden)close();});
  return {sync,close,release,checkWorkout,beginRecording,takeHint,
    lockFor:id=>id && retained?.owner===id ? retained.lock : null,
    verifiedOpening:hint=>retained?.verified.has(hint)===true,
    hasReference:id=>!!id && retained?.owner===id,busy:()=>!!session?.busy()};
})();

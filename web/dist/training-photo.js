'use strict';

// Keep the cue outside workout storage. A standalone preview forgets it when
// closed. A registered workout may reuse it across sets in the same tab.
const TrainingPhoto = (() => {
  const el=id=>document.getElementById(id);
  let retained, session;
  function release() { retained=null; session?.close(); session=null; }
  function checkWorkout(id) {
    if((retained && id!==retained.owner) || (session?.owner && id!==session.owner))release();
  }
  function close() {
    session?.close();
    session=null;
  }
  function mount({video,input,owner,refresh}) {
    close();
    const frame=el('camera-viewport'), row=el('training-photo'), layer=el('photo-overlay');
    const hint=el('photo-hint'), primary=el('photo-action'), other=el('photo-secondary');
    let generation=0,worker,loop,deadline,expiry,tick,still,chosen,previous;
    let mode='idle',recording=false,cue=null,requesting=false,previousTime=-1;
    const alive=()=>!document.hidden && video.isConnected && video.srcObject===input &&
      input.getVideoTracks()[0]?.readyState==='live' && !input.getVideoTracks()[0]?.muted;
    const verify=el('photo-verify');
    let followed=false, confirmAgain=false;
    const busy=()=>['loading','counting','reading','confirm'].includes(mode);
    const status=text=>{if(hint.textContent!==text) hint.textContent=text;};
    function clearPicture(){
      if(still) { still.width=0; still.height=0; still=null; }
      chosen=null; previous=null; layer.replaceChildren();
      frame.classList.remove('photo-freeze');
    }
    function stop(){
      generation++;
      clearInterval(tick);clearTimeout(loop);clearTimeout(deadline);clearTimeout(expiry);
      worker?.terminate();worker=null;
      clearPicture();cue=null;requesting=false;previousTime=-1;
      mode='idle';followed=false;confirmAgain=false;verify.hidden=true;
    }
    function buttons(){
      row.hidden=recording && mode==='idle';
      primary.hidden=recording || ['reading','loading','counting'].includes(mode);
      primary.disabled=mode==='confirm' && !chosen;
      primary.textContent=mode==='confirm'?'是我，锁定本人':mode==='tracking'?'重拍':'拍照锁定本人';
      other.hidden=mode==='idle' || recording;
      other.textContent=mode==='tracking'?'解除':'取消';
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
      loop=setTimeout(()=>sample(false),delay);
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
    function choose(options){
      clearTimeout(expiry);
      mode='confirm';
      const entries=options.map(o=>({...o,style:fits(o.box)})).filter(o=>o.style);
      const usable=entries.filter(o=>o.cue);
      if(!usable.length){
        reset(options.length>1?'画面里的人靠得太近或穿着相似。请错开再拍。':'请让肩膀和膝盖都入镜。上衣和裤子颜色分明时更容易辨认。');
        return;
      }
      const pick=(entry,button)=>{
        chosen=entry.cue;
        layer.querySelectorAll('button').forEach(b=>b.setAttribute('aria-pressed',String(b===button)));
        status('绿框里是你吗？确认后只用本次穿着找你。');
        buttons();
      };
      entries.forEach((entry,i)=>{
        const button=document.createElement('button');
        button.className='photo-person';Object.assign(button.style,entry.style);
        button.type='button';button.textContent=String(i+1);
        button.setAttribute('aria-label','照片中第 '+(i+1)+' 人');
        button.disabled=!entry.cue;
        button.onclick=e=>{e.stopPropagation();if(mode==='confirm' && entry.cue)pick(entry,button);};
        layer.append(button);
        if(entries.length===1)pick(entry,button);
      });
      if(!chosen)status('点一下照片里自己的编号。');
      buttons();refresh();
      // Never leave an abandoned reference photo on screen.
      expiry=setTimeout(()=>reset('确认已超时，照片已清除。'),45000);
    }
    function recheck(){
      verify.hidden=recording;
      status(recording?'录像继续，先练完这组。停录后再核对黄框。':'跟踪中断过。请确认黄框里是你，再继续跟随。');
    }
    function highlight(match,count){
      clearTimeout(expiry);
      layer.replaceChildren();
      const a=previous;previous=match;
      const position=match && fits(match);
      // Require two separate, nearby samples. A stale track or a person who
      // simply moved into an empty frame must never retain the green box.
      const near=a && position && Math.hypot(a.x+a.width/2-match.x-match.width/2,
        a.y+a.height/2-match.y-match.height/2)<Math.max(.055,.55*Math.min(a.height,match.height));
      row.dataset.matched=near?'yes':'no';
      if(!near && (followed || (count>1 && !match)))confirmAgain=true;
      verify.hidden=true;
      if(near){
        const box=document.createElement('i');
        box.className='photo-follow'+(confirmAgain?' photo-check':'');Object.assign(box.style,position);
        layer.append(box);
        if(confirmAgain){
          row.dataset.matched='check';
          recheck();
        }else{
          followed=true;
          status('绿框跟随穿着匹配的人。只辅助取景，原片会录到旁人。');
        }
      }else{
        status(recording?'已暂停跟随，录像继续。先练完这组。':
          count>1?'暂时分不清，请和旁人站开一些。':'正在找你，请让上衣和大腿露出来。');
      }
      expiry=setTimeout(()=>{
        layer.replaceChildren();previous=null;row.dataset.matched='no';verify.hidden=true;
        if(followed)confirmAgain=true;
        status('画面不清楚，已暂停跟随。');
      },1050);
      next();
    }
    async function sample(freeze){
      if(!alive()){reset('画面中断，请重新拍照。');return;}
      if(requesting || !worker)return;
      if(video.readyState<2 || video.paused || !video.videoWidth || video.currentTime===previousTime){
        if(freeze)reset('没拍到新画面，请等镜头恢复后重拍。');
        else next();
        return;
      }
      const token=generation,stamp=performance.now();
      previousTime=video.currentTime;requesting=true;
      const scale=Math.min(1,720/Math.max(video.videoWidth,video.videoHeight));
      const snapshot=document.createElement('canvas');
      snapshot.width=Math.round(video.videoWidth*scale);snapshot.height=Math.round(video.videoHeight*scale);
      if(freeze){
        mode='reading';buttons();
        still=snapshot;
        frame.classList.add('photo-freeze');layer.replaceChildren(still);
        status('正在照片里找人…');
      }
      try{
        snapshot.getContext('2d',{alpha:false}).drawImage(video,0,0,snapshot.width,snapshot.height);
        const image=await createImageBitmap(snapshot);
        if(!freeze){snapshot.width=0;snapshot.height=0;}
        if(token!==generation || !alive()){image.close();return;}
        deadline=setTimeout(fail,12000);
        worker.onmessage=({data})=>{
          if(token!==generation || !alive())return;
          clearTimeout(deadline);requesting=false;
          if(data.failed){fail();return;}
          if(freeze) choose(data.options);
          else highlight(performance.now()-stamp<900?data.match:null,data.count);
        };
        worker.postMessage({image,check:freeze?null:cue},[image]);
      }catch{if(token===generation)fail();}
    }
    function prepare(saved){
      stop();
      if(!alive())return;
      mode='loading';buttons();refresh();
      status('正在打开本机识别，首次需下载约 16 MB。');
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
      confirmAgain=false;verify.hidden=true;
      status('正在重新确认位置…');
    };
    primary.onclick=()=>{
      if(!alive() || recording)return;
      if(mode==='confirm' && chosen && !primary.disabled){
        cue=chosen;
        if(owner)retained={owner,cue};
        track();
      }else if(mode==='idle' || mode==='tracking'){
        retained=null;prepare();
      }
    };
    other.onclick=()=>{
      if(recording)return;
      reset();
    };
    status('5 秒后拍照。仅本机比对穿着，不存照片。首次下载约 16 MB。');
    buttons();
    session={input,owner,video,busy,close(){
      stop();row.hidden=true;primary.onclick=null;other.onclick=null;verify.onclick=null;status('');
    },record(value){
      if(recording===value)return;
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
  }
  window.addEventListener('pagehide',release);
  document.addEventListener('visibilitychange',()=>{if(document.hidden)close();});
  return {sync,close,release,checkWorkout,busy:()=>!!session?.busy()};
})();

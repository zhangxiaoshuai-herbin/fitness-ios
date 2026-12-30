'use strict';

const FitnessCamera = (() => {
  const {templates, free, renderOutline} = FitnessEquipment;
  const automatic={id:'auto',name:'自动识别器械',view:'整台器械入镜',
    instruction:'将镜头对准深蹲架、训练凳、高位下拉机、斜轨腿举机或训练垫。拍徒手动作时选「全身取景」。'};
  let template = templates[0], exercise = null;
  let stream = null, recorder = null, pending = false, request = 0;
  let gate, restoreFree=false, timer, limit, lastVideo, hint = '', dimensions = '', interruption = '';
  let verdict = {ready:false, progress:0};
  let previewTimer, previewEnd=0, failedInput=null;
  // One explicit stop action may open only this recorder's saved movie.
  const analyzeOnStop=new WeakSet();
  let reviewing=null,startedAt=0;
  // One continuous preview, one following take. Never persist the lock or
  // transfer a weight via the video library, a shared station or a new tab.
  let precedingSet=null;
  const stationPreviewMs=90000;
  const finishStation='工位已断开。';
  function clearPreviewLimit(){
    clearTimeout(previewTimer);
    previewEnd=0;
  }
  function expirePreview(){
    if(!previewEnd || recorder)return;
    close('取景已满 90 秒，工位已断开。准备好后请重新扫码。');
  }
  const el = id => document.getElementById(id);
  const track = () => stream?.getVideoTracks()[0];
  const usable = () => track()?.readyState === 'live' && !track().muted && !document.hidden;
  const openPage = () => location.hash === '#camera' && el('camera-viewport');
  const owner = () => {
    const id=history.state?.fitnessCameraSession;
    return id && FitnessWorkout.acceptsRecording(id) ? id : undefined;
  };

  function workoutGuide(name) {
    const guide=shootingGuide(name);
    // A bare squat should not need a rack, nor a piece of equipment never chosen.
    if(guide && (guide.station || guide.name==='平板支撑'))return {...guide,station:guide.station||'mat'};
    return {name,station:free.id,frame:guide?.frame||'整个动作和用到的器材'};
  }
  const confirmed = () => template!==free || !!el('camera-confirm')?.checked;
  const lostWorkout = () => !!history.state?.fitnessCameraSession && !owner();
  function view() {
    const state=history.state;
    const named=(state?.fitnessCameraSession || state?.fitnessCameraGuide) && !state.fitnessStationLink &&
      typeof state.fitnessCameraExercise==='string' && state.fitnessCameraExercise.trim();
    const original=named ? workoutGuide(state.fitnessCameraExercise) : null;
    const stationFree=state?.fitnessStationLink && state.fitnessStationPreset && state.fitnessCameraExercise==='徒手深蹲' && state.fitnessCameraEquipment===free.id;
    const generalAllowed=stationFree || (!state?.fitnessStationLink && (!original || original.station===free.id));
    // A workout with a specific setup must not be saved under the same
    // movement name after aligning an unrelated bench, rack or mat.
    const preset = original && templates.find(item=>item.id===original.station);
    const guides=preset ? [preset] : generalAllowed ? [free,...templates] : [...templates];
    if(!original && !state?.fitnessStationPreset)guides.unshift(automatic);
    if (state?.fitnessCameraEquipment) {
      template=guides.find(item=>item.id===state.fitnessCameraEquipment) || guides[0];
      exercise=original||shootingGuide(state.fitnessCameraExercise)||null;
    }else{
      template=guides[0];exercise=original;
    }
    const general=template===free;
    const options = guides.map(item => '<option value="'+item.id+'" '+(item===template?'selected':'')+'>'+item.name+'</option>').join('');
    const fromWorkout=!!owner();
    const title=exercise?.name||(state?.fitnessStationLink?'工位拍摄':'自由拍摄');
    return '<div class="camera-grid"><section class="camera-deck" aria-label="拍摄这组">'+
      '<header class="camera-bar"><a id="camera-back" href="'+(fromWorkout?'#workout':'#train')+'"><span aria-hidden="true">‹</span>'+
      (fromWorkout?'返回本次训练':'返回训练')+'</a><h1>'+escape(title)+'</h1>'+
      '<label><select aria-label="取景参照" id="camera-equipment" class="select">'+options+'</select></label></header>'+
      '<div class="capture-frame" id="camera-viewport" role="group" aria-label="'+(general?'全身取景区，请确认四角内有足够的动作空间':'自动识别器械，虚线变绿后可以录像')+'">'+
      (template===automatic?'<svg class="camera-idle" aria-hidden="true" viewBox="0 0 126 120" fill="none" stroke="currentColor" stroke-width="3.5" stroke-linecap="round" stroke-linejoin="round">'+
        '<path d="M7 34V16H25 M101 16H119V34 M7 77V95H24 M102 95H119V77" stroke-width="2.5" stroke-dasharray="7 5" />'+
        '<rect x="47" y="9" width="32" height="52" rx="6" transform="rotate(6 63 35)" fill="#222522"/>'+
        '<circle cx="58" cy="19" r="3" fill="currentColor"/><path d="M55 50l12 1M55 67h16M63 69v37M59 69l-21 39M67 69l22 37"/>'+
        '<path d="M90 29l10-4M88 20l5-9" stroke="#f7f4e8"/></svg>':'')+
      '<video id="live" autoplay muted playsinline></video><div class="machine-outline">'+renderOutline(template.id)+'</div>'+
      '<span class="angle-tag">'+template.view+'</span><span class="capture-label" id="capture-label">虚线示意</span><div id="photo-overlay"></div></div>'+
      '<div id="training-photo" hidden><div class="photo-controls"><button id="photo-action" type="button">拍照锁定本人</button><button id="photo-verify" type="button" hidden>框里是我</button><button type="button" id="photo-secondary" hidden>取消</button></div><p id="photo-hint" role="status"></p></div>'+
      '<div id="camera-duration" hidden><div class="take-clock"><time>00:00</time><span> / 03:00</span></div><div class="take-track" aria-hidden="true"></div></div>'+
      '<div class="frame-feedback"><p class="capture-status" id="camera-status" role="status"></p></div><progress id="capture-progress" max="1" value="0" aria-label="机位稳定度"></progress>'+
      (state?.fitnessStationLink?'<p class="muted" id="station-remaining"></p>':'')+
      (general?'<label class="framing-confirm"><input type="checkbox" id="camera-confirm" disabled>已试做，确认动作全程在画面内</label>':'')+
      '<div id="coach-control" hidden><label><span>'+(window.trainingHeadset?'耳机语音':'动作提醒')+'</span><select id="coach-mode" class="select" aria-label="训练提醒方式"><option value="off">关闭</option><option value="live">全程提示</option><option value="rest">只在组间</option></select></label><small></small></div>'+
      '<div id="camera-workout-choice" class="section-gap" hidden><label><input id="camera-attach" type="checkbox"> <span></span></label></div>'+
      '<div class="actions camera-actions">'+button('打开摄像头','start-camera','primary','id="camera-start"')+
      '<button type="button" class="button" id="photo-timed" hidden>是我，5 秒后录</button>'+
      button('开始录像','record','primary','id="camera-record" hidden disabled')+
      '<button type="button" class="button primary" id="camera-analyze" hidden>结束并分析</button>'+
      button('结束录像','stop-record','primary','id="camera-stop" hidden')+'</div><p class="muted section-gap" id="camera-saved" role="status" hidden></p><a id="camera-download" class="button quiet section-gap" hidden>下载本地录像</a></section>'+
      '<aside class="camera-notes"><details class="camera-guide"><summary id="guide-title">怎么摆手机</summary>'+
      '<p id="guide-text">'+template.instruction+'</p>'+
      (general?'<p>让画面两侧留有固定参照。保持机位不动，下一组就能沿用取景。</p>':
        '<p>手脚全程入画。移开遮挡或挪动手机后，等虚线重新变绿。</p>')+
      (exercise&&!general?'<p>'+escape(exercise.name)+' · '+escape(exercise.frame)+'，动作全程留在画面内。</p>':'')+
      '<p>每段最多 3 分钟，静音录像保存在本机。</p></details>'+
      '<details class="photo-guide"><summary>怎样让镜头跟着我？</summary>'+
      '<p>需要动作分析时，从本次训练的动作进入拍摄。锁定本人后，支持分析的动作会显示「结束并分析」。杠铃卧推可直接录，结束后确认绿线贴着自己的杠铃。网页提供文字提醒，安卓内测版可连接耳机。</p>'+
      '<p>打开摄像头，点「拍照锁定本人」。站到训练位置，让肩膀和膝盖都入镜。倒计时 5 秒后拍一张，确认绿框里是你。</p>'+
      '<p>一个人练时，先对齐机位。全身取景先试做一次，确认全程入镜。照片里只有你时，确认绿框后可选 5 秒后录。回到照片里的位置站稳，核对通过才开录。下组机位没变时，还可以选「延时 5 秒」。</p>'+
      '<p>上衣和裤子颜色分明时更容易辨认。换衣服后请重拍。黄框出现时，确认是你再继续。录像仍会拍到旁人，请先征得同意。</p>'+
      '<p>照片只在手机或电脑上处理，不保存原图。同一场训练可沿用穿着信息，解除或结束训练后清除。单独拍摄时，关掉相机即清除。</p>'+
      '<p>关联训练后，开录第一秒仍能跟上你时，会把绿框位置和时间随这段录像保存在本机。拍完立即分析时，会先核对开录位置。对不上时请自己确认。删除录像时一起清除。</p>'+
      '<a href="training-photo-notices.txt" rel="noopener" target="_blank">识别组件和许可</a></details>'+
      '<details class="camera-station"><summary>使用健身房工位</summary><p>用手机系统相机扫描器械旁的二维码。准备把这台设备当摄像头时，再设置工位。</p>'+FitnessStation.entrance()+'</details></aside></div>';
  }

  function reset(message='') {
    restoreFree=false;
    if(el('camera-confirm'))el('camera-confirm').checked=false;
    gate?.reset();
    verdict = {ready:false, progress:0};
    hint = message;
  }

  function showGuide() {
    const viewport=el('camera-viewport');
    const detected=templates.find(t=>t.id===(verdict.equipment||verdict.suggestion));
    const guide=template===automatic ? (detected||automatic) : template;
    const reverse=!!guide.otherSide && !!verdict.reverse;
    const label=guide.otherSide && !verdict.equipment && !verdict.suggestion && !reverse
      ? '两侧都可拍' : reverse?guide.otherSide:guide.view;
    const angle=viewport.querySelector('.angle-tag');
    if(angle.textContent!==label)angle.textContent=label;
    if(viewport.dataset.guide!==guide.id || viewport.dataset.reverse!==String(reverse)){
      viewport.dataset.reverse=String(reverse);
      viewport.dataset.guide=guide.id;
      viewport.querySelector('.machine-outline').innerHTML=renderOutline(guide.id,reverse);
      el('guide-title').textContent=guide===automatic?'三脚架怎么摆？':guide===free?'怎么拍全身？':guide.name+'怎么拍？';
      el('guide-text').textContent=guide.instruction;
    }
    viewport.classList.toggle('auto-guide',template!==free);
  }

  function updateClock() {
    const seconds=Math.max(0,Math.min(180,Math.floor((performance.now()-startedAt)/1000)));
    const pad=n=>String(n).padStart(2,'0');
    const text=pad(Math.floor(seconds/60))+':'+pad(seconds%60);
    const duration=el('camera-duration'), clock=duration.querySelector('time');
    if(clock.textContent===text && duration.dataset.elapsed===String(seconds))return;
    clock.textContent=text;
    duration.dataset.elapsed=String(seconds);
    duration.classList.toggle('nearly-done',seconds>=165);
    duration.style.setProperty('--elapsed',(seconds*100/180)+'%');
  }

  function timedPosition(){
    if(!openPage() || !owner() || history.state?.fitnessStationLink || !ClipCount.supports(exercise?.name) ||
       !usable() || !verdict.ready || recorder || reviewing || !window.MediaRecorder || dialog.open)return null;
    return gate?.positionKey?.() ?? null;
  }

  function controls() {
    if (!openPage()) return;
    const recording = !!recorder;
    const linked=owner(), lost=!!history.state?.fitnessCameraSession && !linked;
    TrainingPhoto.sync({video:el('live'), input:stream, owner:linked, recording, reviewing:!!reviewing,
      active:!!stream && usable() && !lost,refresh:controls,position:timedPosition,confirmed,
      confirmFrame:key=>{
        const field=el('camera-confirm');
        if(template!==free || !key || key!==timedPosition() || !field || field.disabled)return false;
        field.checked=true;
        return true;
      },
      repeatAllowed:()=>lastVideo?.owner===owner() && lastVideo?.verified && !!lastVideo.id,
      startTimed:check=>record(check)});
    const remaining=el('station-remaining');
    if(remaining){
      const seconds=Math.max(0,Math.ceil((previewEnd-performance.now())/1000));
      const info=recording?'单段最长 3 分钟，停录后工位会自动换码。':
        previewEnd?'取景还剩 '+seconds+' 秒，超时请重新扫码。':
        FitnessStation.invited()?'每次扫码拍一组，连上后请在 90 秒内开始。':'';
      remaining.hidden=!info;
      if(remaining.textContent!==info)remaining.textContent=info;
    }
    const capture = el('camera-record');
    const start = el('camera-start');
    const active=FitnessWorkout.id();
    const choice=el('camera-workout-choice'), attach=el('camera-attach');
    choice.hidden=lost || !(active && (FitnessStation.invited() || FitnessStation.connected()));
    attach.checked=!!linked;
    attach.disabled=recording||pending||lost;
    if(!choice.hidden)choice.querySelector('span').textContent='附到本次训练 · '+FitnessWorkout.name();
    el('camera-back').href=linked?'#workout':'#train';
    if(el('camera-back').dataset.target!==String(!!linked)){
      el('camera-back').setAttribute('aria-label',linked?'返回本次训练':'返回训练');
      el('camera-back').dataset.target=String(!!linked);
    }
    const needsScan=history.state?.fitnessStationLink && !FitnessStation.invited() && !FitnessStation.connected();
    start.textContent = needsScan?'请重新扫码':FitnessStation.invited()?'确认连接工位':FitnessStation.connected()?'结束工位连接':stream?'关闭摄像头':'打开摄像头';
    start.className='button '+(stream?'quiet':'primary');
    start.disabled = pending || recording || needsScan || lost;
    start.hidden = recording;
    el('camera-equipment').disabled = recording || pending || lost || el('camera-equipment').options.length===1 ||
      (history.state?.fitnessStationPreset && (FitnessStation.invited() || FitnessStation.connected()));
    showGuide();
    for(const line of el('camera-viewport').querySelectorAll('[data-rail]')){
      line.classList.toggle('miss',!recording && verdict.rail===Number(line.dataset.rail));
    }
    const approval=el('camera-confirm');
    if(approval){
      const choosingPhoto=el('training-photo').dataset.mode==='confirm';
      approval.disabled=!usable()||!verdict.ready||recording||lost||(TrainingPhoto.busy() && !choosingPhoto);
      if(!verdict.ready||lost)approval.checked=false;
    }
    if (TrainingPhoto.busy()) {
      el('camera-equipment').disabled=true;
      attach.disabled=true;
    }
    capture.disabled = !!reviewing || TrainingPhoto.busy() || !usable() || !verdict.ready || !confirmed() || lost || recording || !window.MediaRecorder;
    const choosing=TrainingPhoto.busy();
    capture.hidden = !stream || recording || choosing;
    const deck=el('camera-viewport').closest('.camera-deck');
    deck.classList.toggle('is-filming',recording);
    deck.classList.toggle('has-camera',!!stream);
    deck.classList.toggle('is-choosing',choosing);
    const canAnalyze=!!linked && !history.state?.fitnessStationLink && ClipCount.supports(exercise?.name);
    const needsPhoto=canAnalyze && exercise.name!=='杠铃卧推' && !TrainingPhoto.hasReference(linked);
    deck.classList.toggle('offer-lock',needsPhoto);
    const coach=el('coach-control'), mode=el('coach-mode');
    const inactive=recording && mode.value==='off';
    coach.classList.toggle('hide-mode',inactive);
    mode.disabled=inactive;
    const analyze=el('camera-analyze'), stop=el('camera-stop');
    const direct=recording && !lost && canAnalyze && !needsPhoto;
    analyze.hidden=!direct;
    stop.hidden=!recording;
    stop.textContent=direct?'仅结束录像':'结束录像';
    stop.className='button '+(direct?'quiet':'primary');
    el('camera-duration').hidden=!recording;
    if(recording){
      el('capture-label').textContent='录像中';
      updateClock();
    }
    else el('capture-label').textContent=!stream?'取景示意':template===free?'实时取景':
      verdict.ready?'已对齐':verdict.code==='holding'?'保持稳定':verdict.suggestion?'请调整':'自动识别中';
    el('camera-viewport').classList.toggle('aligned', verdict.ready && !recording);
    el('camera-viewport').classList.toggle('is-recording', recording);
    el('capture-progress').value = verdict.progress || 0;
    let message = template===free?'试做一次，确认从头到脚都能拍到。':
      template===automatic?'把整台器械放进画面，虚线变绿就能拍。':'把'+template.name+'对准虚线，变绿就能拍。';
    if (FitnessStation.invited()) message = '已扫描工位。确认连接后，设备才会传送画面。';
    if (needsScan) message = '请用系统相机扫描工位屏幕上的新二维码。';
    if (!pending && !stream && !needsScan && !FitnessStation.invited() && canAnalyze)
      message += exercise.name==='杠铃卧推'?' 杠铃两端都要入镜，录完确认自己的杠铃。':needsPhoto?' 拍照锁定后，录完能直接看分析。':' 本次训练已拍过照，会自动找你。';
    if (pending) message = '正在连接摄像头…';
    if (stream) message = verdict.message || (template===free?'正在检查画面…':'正在识别器械…');
    if (stream && !window.MediaRecorder) message = '此浏览器可校准取景，录像需要支持 MediaRecorder 的浏览器。';
    if (stream && template===free && verdict.ready) message=confirmed()?'取景已确认，可以开拍。':'画面已稳，试做一次后确认完整入镜。';
    if (hint) message = hint;
    if (choosing) message='';
    // A detached recording belongs in the local library. Its download must
    // never reappear in the next workout, standalone preview or station turn.
    const relevant = lastVideo && (!lost || !lastVideo.owner) &&
      lastVideo.session === (history.state?.fitnessCameraSession || undefined) &&
      lastVideo.source === (history.state?.fitnessStationLink ?? null);
    // Keep the save receipt visible without hiding live framing instructions.
    const receipt = el('camera-saved');
    capture.textContent=relevant && lastVideo.id?'录下一组':needsPhoto?'仅录像':'开始录像';
    const separate = relevant && !recording && (!!stream || lost) && !!lastVideo.message;
    const failed=stream && failedInput===stream && !recording;
    receipt.hidden = !separate && !failed;
    const savedText = failed?'这次没有录到视频。请重新试录，或用系统相机拍好后从相册导入。':separate ? lastVideo.message : '';
    if (receipt.textContent !== savedText) receipt.textContent = savedText;
    if (relevant && !recording && !stream && lastVideo.message && !hint) message = lastVideo.message;
    if (recording) {
      const cue=exercise?.name==='杠铃卧推'?'推起回位':exercise?.name==='高位下拉'?'上放回位':exercise?.name==='俯卧撑'?'撑起':exercise?.name?.includes('深蹲')?'站稳':'回到起始位置';
      message='最后一次'+cue+'后，等 1 秒再结束录像。';
    }
    if (lost) message='原训练已结束或已切换，也可能暂时无法读取。取景已停止。'+
      (hint && !stream && !recording ? hint : '请返回训练页重新进入拍摄。');
    const status=el('camera-status');
    if (status.textContent!==message) status.textContent=message;
    const download=el('camera-download');
    download.hidden = !relevant || recording || !!failed;
    if (!download.hidden) {
      download.href=lastVideo.url;
      download.download='训练录像.'+lastVideo.ext;
    } else download.removeAttribute('href');
  }

  function checkWorkout() {
    if (!openPage() || !lostWorkout()) return;
    TrainingPhoto.release();
    if (pending || stream || recorder?.state==='recording' || FitnessStation.connected() || FitnessStation.invited()) {
      close();
    } else controls();
  }

  function evaluate() {
    if (!openPage() || !(stream || pending)) return;
    if (lostWorkout()) { checkWorkout(); return; }
    if (recorder) { updateClock();return; }
    if (!stream || reviewing) return;
    if (!usable()) {
      reset('摄像画面中断，恢复后自动检查机位。');
    } else {
      verdict = template===free ? gate.sampleFree(el('live'),performance.now())
        : gate.sampleMachine(el('live'),template===automatic?null:template,performance.now());
      if (verdict.code==='retap') reset(verdict.message);
      else if(verdict.code!=='checking'){
        if(restoreFree && verdict.ready && el('camera-confirm'))el('camera-confirm').checked=true;
        restoreFree=false;
        if(template!==free || verdict.code==='edges' || verdict.ready)hint='';
      }
    }
    controls();
  }

  function mount() {
    if (!gate) gate=FitnessAlignment.create();
    clearInterval(timer);
    const video=el('live');
    el('camera-equipment').onchange=event=>{
      if (recorder || pending || event.target.disabled) return;
      const retainName=!!(owner()||history.state?.fitnessCameraGuide)&&!history.state?.fitnessStationLink;
      const chosen=[automatic,...templates].find(item=>item.id===event.target.value)||
        (event.target.value===free.id&&!history.state?.fitnessStationLink&&(!exercise||exercise.station===free.id)?free:null);
      if(!chosen||history.state?.fitnessStationPreset||!Array.from(event.target.options).some(o=>o.value===chosen.id))return;
      precedingSet=null;
      template=chosen;
      if(!retainName)exercise=null;
      history.replaceState({...history.state,fitnessCameraEquipment:template.id,fitnessCameraExercise:exercise?.name??null},'');
      reset();
      render();
    };
    video.onresize=()=>{
      if (!stream || !video.videoWidth) return;
      const size=video.videoWidth+'x'+video.videoHeight;
      if (dimensions && size!==dimensions) {
        reset(template===free?'画面大小变了，请再试做一次。':'画幅已变，正在重新对齐。');
      }
      dimensions=size;
      controls();
    };
    el('camera-start').onclick=()=>stream?close():start();
    el('camera-attach').onchange=event=>{
      if (event.target.disabled || lostWorkout()) { controls(); return; }
      precedingSet=null;
      history.replaceState({...history.state,fitnessCameraSession:event.target.checked?FitnessWorkout.id():null},'');
      controls();
    };
    const approval=el('camera-confirm');
    if(approval)approval.onchange=()=>{hint='';evaluate();};
    el('camera-record').onclick=()=>record();
    el('camera-stop').onclick=()=>finishRecording();
    el('camera-analyze').onclick=()=>{
      if(el('camera-analyze').hidden || recorder?.state!=='recording' || !owner() || !usable())return;
      analyzeOnStop.add(recorder);
      finishRecording();
    };
    if (stream) video.srcObject=stream;
    timer=setInterval(evaluate,180);
    if(stream)CoachVoice.mount(exercise?.name,owner(),data.logs);
    controls();
  }

  async function start() {
    if (lostWorkout()) { checkWorkout(); return; }
    if (!openPage() || document.hidden || pending || stream || recorder ||
        (history.state?.fitnessStationLink && !FitnessStation.invited())) return;
    if (!navigator.mediaDevices?.getUserMedia) {
      hint='无法使用摄像头，请通过支持摄像头的浏览器打开 HTTPS 网页。'; controls();return;
    }
    const seq=++request;
    pending=true;reset();controls();
    try {
      const input=FitnessStation.invited()
        ?await FitnessStation.connect(()=>close('工位连接已结束。再次使用请扫描新的二维码。'))
        :await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'},aspectRatio:{ideal:4/3}},audio:false});
      if (seq!==request || !openPage() || document.hidden || lostWorkout()) {
        input.getTracks().forEach(t=>t.stop());
        if (seq===request) close();
        return;
      }
      stream=input;
      CoachVoice.mount(exercise?.name,owner(),data.logs);
      if(FitnessStation.connected()){
        previewEnd=performance.now()+stationPreviewMs;
        previewTimer=setTimeout(()=>{if(stream===input)expirePreview();},stationPreviewMs);
      }
      const camera=track();
      camera.onended=()=>{if(stream===input) close(history.state?.fitnessStationLink?'工位连接已结束。再次使用请扫描新的二维码。':'摄像头已断开，请重新打开。');};
      camera.onmute=()=>{if(stream===input){reset(template===free?'画面断了，恢复后再确认一次取景。':'画面中断，恢复后自动检查机位。');controls();}};
      el('live').srcObject=input;
    } catch(e) { if(seq===request) hint=e.name==='Error'?e.message:'摄像头未打开，请检查权限与设备连接后重试。'; }
    finally { if(seq===request){pending=false;controls();} }
  }

  function close(message='') {
    CoachVoice.close();
    ++request; pending=false;reviewing=null;precedingSet=null;
    TrainingPhoto.close();
    clearPreviewLimit();
    if (recorder?.state==='recording') {
      interruption=message||'已离开取景。';
      recorder.stop();
    }
    FitnessStation.closeViewer();
    if (stream) stream.getTracks().forEach(t=>{t.onended=null;t.onmute=null;t.stop();});
    stream=null; failedInput=null; dimensions='';
    const video=el('live');
    if (video) video.srcObject=null;
    reset(message);
    if (openPage()) {controls();}
  }

  function leave() {
    clearInterval(timer);
    close();
  }

  function finishRecording(message=''){
    if(recorder?.state!=='recording')return;
    if(FitnessStation.connected()){
      // stop() schedules the final blob. Preserve the download and workout
      // captured by onstop, but release the live peer in this same click.
      close(message+finishStation);
    }else{
      interruption=message;
      recorder.stop();
    }
  }

  // Some Android WebViews advertise H.264 but stop with a zero-byte file
  // as soon as encoding starts. Prefer an explicit WebM encoder there.
  function createRecorder(input){
    if(/Android/i.test(navigator.userAgent) && typeof MediaRecorder.isTypeSupported==='function'){
      for(const mimeType of ['video/webm;codecs=vp8','video/webm;codecs=vp9']){
        try {
          if(MediaRecorder.isTypeSupported(mimeType))return new MediaRecorder(input,{mimeType});
        } catch { /* A capability probe is not a guarantee. */ }
      }
    }
    return new MediaRecorder(input);
  }

  // Read the live authorization at review time. Retain just the opening
  // geometry here, never the photo, a stream or the capture callback.
  function attachReviewStatus(clip,opening) {
    Object.defineProperty(clip,'verified',{
      get:()=>clip.reviewable && TrainingPhoto.verifiedOpening?.(opening)===true
    });
  }

  function record(check=null) {
    if(previewEnd && performance.now()>=previewEnd){expirePreview();return;}
    if (!openPage() || recorder || reviewing || !usable() || TrainingPhoto.busy() || !window.MediaRecorder) return;
    evaluate();
    if (!verdict.ready || !confirmed() || lostWorkout() || (check && !check())) return;
    try {
      const input=stream, active=createRecorder(input), chunks=[], recordingOwner=owner(), label=exercise?.name||templates.find(t=>t.id===verdict.equipment)?.name||template.name;
      const source=history.state?.fitnessStationLink??null;
      const lock=TrainingPhoto.lockFor(recordingOwner);
      const previous=!source && lock && precedingSet?.lock===lock && precedingSet.name===label &&
        precedingSet.owner===recordingOwner && precedingSet.id===lastVideo?.id && lastVideo.verified ? precedingSet : null;
      precedingSet=null;
      let encoderFailed=false;
      active.onerror=()=>{encoderFailed=true;};
      active.ondataavailable=e=>{if(e.data.size) chunks.push(e.data);};
      active.onstop=()=>{
        clearTimeout(limit);
        // A browser may stop a recorder on its own (e.g. encoder failure).
        if(source && stream===input && FitnessStation.connected())close(finishStation);
        const stopped=(encoderFailed?'录制中断，原片可能不完整。':'')+(interruption || (source?finishStation:''));
        interruption='';
        const type=active.mimeType||chunks[0]?.type||'video/webm';
        const clip=new Blob(chunks,{type});
        CoachVoice.end(!!stopped || !clip.size || lostWorkout());
        if (clip.size) {
          if (lastVideo) URL.revokeObjectURL(lastVideo.url);
          const savedOwner=FitnessWorkout.acceptsRecording(recordingOwner)?recordingOwner:undefined;
          const local={url:URL.createObjectURL(clip),ext:type.includes('mp4')?'mp4':'webm',
            owner:savedOwner,session:recordingOwner,source};
          local.message=(stopped?stopped+' ':'')+'正在保存本机录像，也可直接下载。';
          lastVideo=local;
          window.dispatchEvent(new Event('fitness-clip-ready'));
          const opening=TrainingPhoto.takeHint?.(active,savedOwner);
          FitnessClips.save(clip,savedOwner,label,local.ext,false,opening).then(id=>{
            local.id=id;
            local.reviewable=!!opening && !stopped && ClipCount.supports(label);
            attachReviewStatus(local,opening);
            local.message=(stopped?stopped+' ':'')+(savedOwner?'录像已保存到本次训练。':
              recordingOwner?'已录部分保存在「我的」本机录像库，未关联训练。':'录像已保存到「我的」本机录像库。');
            window.dispatchEvent(new Event('fitness-clip-ready'));
            if (openPage()) controls();
            // Keep the preview (never the recorder) live for the next set.
            // Leaving the camera or starting another take cancels this request.
            if(analyzeOnStop.has(active) && savedOwner && !source && !stopped && ClipCount.supports(label)){
              const current=()=>lastVideo===local && openPage() && stream===input && !recorder &&
                owner()===savedOwner && usable();
              if(current() && !dialog.open){
                FitnessWorkout.reviewTake(local,current,(amount,kg,name,direct)=>{
                  local.reviewedMovement=label;
                  local.message='已记入本次训练 · '+name+' '+amount+' 次'+(kg>0?' · '+kg+' kg':'')+'。';
                  if(direct && current() && name===label && kg>0 && local.verified && lock && lock===TrainingPhoto.lockFor(savedOwner))
                    precedingSet={id,owner:savedOwner,name,lock};
                  if(current())controls();
                },previous).then(video=>{
                  if(!video || !current() || !dialog.open || !dialog.contains(video))return;
                  reviewing=video;
                  controls();
                  const approved=template===free && (restoreFree || confirmed());
                  onDialogClose(video,()=>{
                    if(reviewing!==video)return;
                    reviewing=null;
                    if(!current())return;
                    restoreFree=gate.resume(el('live')) && approved;
                    verdict={code:'checking',message:'正在核对机位…',ready:false,progress:0};
                    controls();
                  });
                }).catch(()=>{if(current())alertText('录像已保存，可以在训练报告里重新打开。');});
              }
            }
            if(savedOwner)FitnessClips.count(savedOwner).then(n=>{
              if(lastVideo===local && n>1){
                local.message+=' 本次已存 '+n+' 段。';
                if(openPage())controls();
              }
            }).catch(()=>{});
          }).catch(()=>{
            local.message='浏览器无法保存录像，请在关闭页面前下载。';
            if (openPage()) controls();
            alertText('录像未能写入本机录像库，请下载保存。');
          });
        }
        if(!clip.size && stream===input)failedInput=input;
        recorder=null;
        if(clip.size && !encoderFailed && stream===input && !source && openPage() && usable() && !lostWorkout()){
          // The screen may still show the last encoded frame. Measure a
          // stalled preview from stop, not from the start of the set.
          restoreFree=gate.resume(el('live')) && template===free && confirmed();
          verdict={code:'checking',message:'正在核对机位…',ready:false,progress:0};
          hint='';
          evaluate();
        }else{
          reset(clip.size?'':lostWorkout()?'没收到录像画面，这一段未保存。':
            (stopped?stopped+' ':'')+'未收到录像数据，请重新校准后再试。');
        }
        if (openPage()) { controls(); }
      };
      active.start(1000);
      startedAt=performance.now();
      failedInput=null;
      TrainingPhoto.beginRecording?.(active,recordingOwner);
      clearPreviewLimit();
      recorder=active;hint='';interruption='';
      const reviewed=!!recordingOwner && lastVideo?.owner===recordingOwner && lastVideo.reviewedMovement===label;
      const entry=reviewed && lastVideo.verified ?
        FitnessWorkout.reviewedSet(recordingOwner,label,lastVideo.id) : null;
      CoachVoice.start(active,recordingOwner,label,{lock:TrainingPhoto.lockFor(recordingOwner),reviewed,entry});
      limit=setTimeout(()=>{
        if(recorder===active && active.state==='recording'){
          finishRecording('本段已录满 3 分钟。');
        }
      },180000);
      controls();
    } catch {failedInput=stream;hint='当前设备无法开始录像，请检查摄像头后重试。';controls();}
  }

  document.addEventListener('visibilitychange',()=>{
    if (document.hidden && openPage() && (stream || pending || FitnessStation.connected() || recorder)) {
      close('切到后台，取景已停止。');
    }
  });
  function enterForWorkout(name,id=null) {
    const item=workoutGuide(name);
    reset();
    location.hash='camera';
    history.replaceState({fitnessCameraSession:id,fitnessCameraGuide:!id,fitnessCameraEquipment:item.station,
      fitnessCameraExercise:item.name},'');
  }
  function videoFor(id) {
    return id && lastVideo?.owner===id ? lastVideo : null;
  }
  function forgetClip(id) {
    if (lastVideo?.id===id) {URL.revokeObjectURL(lastVideo.url);lastVideo=null;}
  }
  return {view,mount,leave,checkWorkout,enterForWorkout,videoFor,forgetClip};
})();

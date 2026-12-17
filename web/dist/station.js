'use strict';

const FitnessStation=(()=>{
  let host=null, viewer=null, invitation=null;
  const online='https://fitness-calendar-training.zhw445611.chatgpt.site/';
  const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
  const byId=id=>document.getElementById(id);
  const presets={airsquat:'徒手深蹲',squat:'杠铃背蹲',bench:'杠铃卧推',pulldown:'高位下拉',legpress:'腿举',pushup:'俯卧撑'};
  const presetStorage='fitness-station-exercise-v1';
  let preferredPreset='';
  try{
    const saved=localStorage.getItem(presetStorage);
    if(Object.hasOwn(presets,saved))preferredPreset=saved;
  }catch{}
  function readLink(){
    const match=/^#pair\/([a-f0-9-]{36})\/([a-f0-9-]{36})(?:\/([a-z]+))?$/.exec(location.hash);
    if(!match || (match[3] && !Object.hasOwn(presets,match[3])))return false;
    invitation={id:match[1],ticket:match[2]};
    const name=presets[match[3]];
    const preset=name?{fitnessStationPreset:true,fitnessCameraExercise:name,fitnessCameraEquipment:match[3]==='airsquat'?'free':shootingGuide(name).station}:{fitnessCameraEquipment:FitnessEquipment.templates[0].id};
    history.replaceState({fitnessStationLink:crypto.randomUUID(),...preset},'','#camera');
    return true;
  }
  async function api(action,data,closing=false){
    const response=await fetch('/api/station/'+action,{method:'POST',headers:{'Content-Type':'application/json'},
      cache:'no-store',body:JSON.stringify(data),keepalive:closing,signal:AbortSignal.timeout(action==='viewer'||action==='host'?2400:8000)});
    const result=await response.json().catch(()=>null);
    if(!response.ok || !result){
      const error=new Error(result?.message||'工位连接失败，请重新扫码。');
      error.permanent=response.status>=400 && response.status<500 && response.status!==429;
      throw error;
    }
    return result;
  }
  async function heartbeat(action,data,active) {
    for(let failures=0;active();failures++){
      try {return await api(action,data);}
      catch(error){if(error.permanent || failures>=2)throw error;}
      await wait(450);
    }
    return null;
  }
  function stopPeer(s){
    clearTimeout(s.turnTimer);
    // End local video immediately. A direct stop signal lets the host turn
    // its lens off without waiting for the next HTTP poll, even if release
    // cannot reach the server. Never keep video alive for that signal.
    s.stream?.getTracks().forEach(track=>track.stop());
    s.stream=null;
    const pc=s.pc;
    if(!pc)return;
    s.pc=null;
    pc.onconnectionstatechange=null;
    pc.ontrack=null;
    const channel=s.stopChannel;
    s.stopChannel=null;
    if(channel?.readyState==='open'){
      try{
        channel.onclose=()=>pc.close();
        channel.send('stop');
        channel.close();
        setTimeout(()=>pc.close(),400);
        return;
      }catch{}
    }
    pc.close();
  }
  function closeHost(message='工位已关闭'){
    const s=host;
    host=null;
    if(s){stopPeer(s);if(s.control)api('shutdown',{id:s.id,control:s.control},true).catch(()=>{});}
    const end=byId('station-end'), select=byId('station-preset');
    if(end)end.hidden=true;
    if(select)select.disabled=false;
    const box=byId('station-code');
    if(box)box.replaceChildren();
    const link=byId('station-link');
    if(link)link.hidden=true;
    const action=byId('station-open');
    if(action){action.textContent='启用这台设备';action.disabled=false;action.className='button primary';}
    const status=byId('station-status');
    if(status)status.textContent=message;
  }
  async function releaseViewer({id,lease}){
    // Each release addresses only its own lease. A retry after a lost
    // response cannot terminate the next trainee's turn.
    try{await api('release',{id,lease},true);}
    catch(error){
      if(!error.permanent){
        await wait(300);
        await api('release',{id,lease},true).catch(()=>{});
      }
    }
  }
  function closeViewer(){
    invitation=null;
    const s=viewer;
    viewer=null;
    if(s){stopPeer(s);if(s.lease)releaseViewer(s);}
  }
  function showQR(s,ticket){
    const box=byId('station-code'), link=byId('station-link');
    if(!box || !link)return;
    if(s.ticket===ticket && (ticket?box.firstChild:!box.firstChild))return;
    s.ticket=ticket;box.replaceChildren();link.hidden=true;
    if(!ticket)return;
    const url=new URL(location.href);
    url.hash='pair/'+s.id+'/'+ticket+(s.preset?'/'+s.preset:'');
    const code=qrcode(0,'M');code.addData(url.href);code.make();
    // Give every square the same pixel width and keep a white border on all sides.
    const side=code.getModuleCount()+10;
    const cell=Math.max(1,Math.floor(Math.min(320,box.clientWidth||300)/side));
    box.style.setProperty('--qr-size',(side*cell)+'px');
    box.innerHTML=code.createSvgTag({cellSize:cell,margin:5*cell,scalable:true});
    link.href=url.href;link.hidden=false;
  }
  async function describe(pc,description){
    await pc.setLocalDescription(description);
    const start=Date.now();
    while(pc.iceGatheringState!=='complete' && Date.now()-start<2500 && pc.signalingState!=='closed')await wait(60);
    return pc.localDescription.sdp;
  }
  function endLease(s,lease,message){
    if(host!==s || !lease || s.lease!==lease || s.endingLease===lease)return;
    s.endingLease=lease;
    s.notice=message;
    stopPeer(s);
    const end=byId('station-end'), status=byId('station-status');
    if(end)end.disabled=true;
    if(status)status.textContent='镜头已关闭，正在刷新连接码。';
  }
  async function answer(s,state){
    const pc=new RTCPeerConnection({iceServers:[]});
    s.pc=pc;
    pc.ondatachannel=({channel})=>{
      if(channel.label!=='station-release' || host!==s || s.pc!==pc){channel.close();return;}
      const stop=()=>{
        if(host===s && s.pc===pc)endLease(s,state.lease,'上一位的连接已结束。');
      };
      channel.onmessage=event=>{if(event.data==='stop')stop();};
      channel.onclose=stop;
    };
    pc.onconnectionstatechange=()=>{
      if(host!==s || s.pc!==pc)return;
      if(pc.connectionState==='connected')s.wasConnected=true;
      if(['failed','closed','disconnected'].includes(pc.connectionState)){
        endLease(s,state.lease,'上一位的画面已断开。');
      }
    };
    // Open the lens only after the trainee explicitly connects.
    const stream=await navigator.mediaDevices.getUserMedia({audio:false,video:{facingMode:{ideal:'environment'},aspectRatio:{ideal:4/3}}});
    if(host!==s || s.pc!==pc){stream.getTracks().forEach(t=>t.stop());return;}
    s.stream=stream;
    stream.getVideoTracks().forEach(track=>{
      track.onended=()=>{if(s.pc===pc)endLease(s,state.lease,'摄像头已断开，请检查设备。');};
      pc.addTrack(track,stream);
    });
    await pc.setRemoteDescription({type:'offer',sdp:state.offer});
    const sdp=await describe(pc,await pc.createAnswer());
    if(host===s && s.pc===pc)await api('answer',{id:s.id,control:s.control,lease:state.lease,sdp});
  }
  async function launchHost(){
    if(host){closeHost();return;}
    const s={preset:preferredPreset};host=s;
    byId('station-preset').disabled=true;
    const status=byId('station-status');
    byId('station-open').textContent='关闭工位';
    byId('station-open').className='button quiet';
    try{
      if(!navigator.mediaDevices?.getUserMedia || !window.RTCPeerConnection)throw new Error('请用有摄像头的设备通过 HTTPS 打开。');
      status.textContent='请允许此工位在连接期间使用摄像头。';
      const probe=await navigator.mediaDevices.getUserMedia({audio:false,video:true});
      probe.getTracks().forEach(track=>track.stop());
      if(host!==s)return;
      Object.assign(s,await api('open',{}));
      if(host!==s){await api('shutdown',{id:s.id,control:s.control});return;}
      while(host===s){
        const state=await heartbeat('host',{id:s.id,control:s.control},()=>host===s);
        if(host!==s || !state)break;
        if(s.lease!==state.lease){
          stopPeer(s);
          s.lease=state.lease;
          s.endingLease=null;
          s.claimedAt=Date.now();
          s.wasConnected=false;
          if(s.lease){
            s.notice='';
            // A live heartbeat is not proof that someone is still training.
            s.turnTimer=setTimeout(()=>endLease(s,state.lease,'本次连接已到时。'),330000);
          }
        }
        showQR(s,state.ticket);
        const end=byId('station-end');
        if(end){
          end.hidden=!state.lease;
          end.disabled=!!s.endingLease;
          end.onclick=()=>endLease(s,state.lease,'上一位的连接已结束。');
        }
        if(state.lease && !s.wasConnected && Date.now()-s.claimedAt>25000){
          endLease(s,state.lease,'上一次连接超时。');
        }
        if(s.endingLease){
          // Keep this peer closed even if a delayed poll still contains its offer.
          // The server applies the command only to this specific lease.
          try{await api('eject',{id:s.id,control:s.control,lease:s.endingLease});}
          catch(error){if(error.permanent)throw error;}
        }else if(state.offer && !s.pc){
          answer(s,state).catch(()=>endLease(s,state.lease,'上一次未能接通画面。'));
        }
        const currentStatus=byId('station-status');
        if(host!==s)break;
        if(currentStatus)currentStatus.textContent=s.endingLease?'镜头已关闭，正在刷新连接码。':
          state.lease?(s.pc?.connectionState==='connected'?'摄像头使用中 · 画面传至本次连接的手机':'训练者已连接 · 正在准备画面'):
          (s.notice||'')+'等待扫码 · 镜头已关闭';
        await wait(1200);
      }
    }catch(e){if(host===s)closeHost(e.message||'无法连接工位。');}
  }
  async function connect(onLost){
    if(!invitation)throw new Error('请用系统相机扫描工位屏幕上的二维码。');
    const s={id:invitation.id};viewer=s;
    try{
      const joined=await api('join',invitation);
      s.lease=joined.lease;
      if(viewer!==s){releaseViewer(s);throw new Error('连接已取消。');}
      invitation=null;
      const pc=new RTCPeerConnection({iceServers:[]});s.pc=pc;
      pc.addTransceiver('video',{direction:'recvonly'});
      // Older browsers can still use the HTTP release and expiry checks.
      try{s.stopChannel=pc.createDataChannel('station-release');}catch{}
      pc.ontrack=e=>{s.stream=new MediaStream([e.track]);};
      const auth={id:s.id,lease:s.lease};
      await api('offer',{...auth,sdp:await describe(pc,await pc.createOffer())});
      const until=Date.now()+23000;
      while(viewer===s && Date.now()<until){
        const state=await api('viewer',auth);
        if(viewer!==s)break;
        if(state.answer&&!pc.remoteDescription)await pc.setRemoteDescription({type:'answer',sdp:state.answer});
        if(pc.connectionState==='connected'&&s.stream){
          (async()=>{
            try{
              while(viewer===s){
                await wait(1700);
                if(viewer!==s)return;
                if(['failed','closed','disconnected'].includes(pc.connectionState))throw new Error();
                await heartbeat('viewer',auth,()=>viewer===s && pc.connectionState==='connected');
                if(viewer===s && pc.connectionState!=='connected')throw new Error();
              }
            }catch{if(viewer===s){closeViewer();onLost();}}
          })();
          return s.stream;
        }
        await wait(450);
      }
      throw new Error('无法取得工位画面。请确认双方连接同一 Wi-Fi、可相互访问，然后重新扫码。');
    }catch(e){if(viewer===s)closeViewer();throw e;}
  }
  function view(){
    const selected=host?.preset??preferredPreset;
    const options=Object.entries(presets).map(([key,name])=>{
      const equipment=key==='airsquat'?FitnessEquipment.free:FitnessEquipment.templates.find(t=>t.id===shootingGuide(name).station);
      return '<option value="'+key+'" '+(key===selected?'selected':'')+'>'+escape(equipment.name+' · '+name)+'</option>';
    }).join('');
    return '<a class="focus-back" href="#camera">‹ 返回拍摄</a>'+head('合作健身房工位','将这台带摄像头的设备固定在器械旁，屏幕朝向训练者。')+
      '<section class="panel vspace"><h2>扫码连接摄像头</h2><p>训练者用手机系统相机扫码，登录后确认连接。两台设备需连接同一可互访的 Wi-Fi。</p>'+
      '<label>这台设备拍什么<select id="station-preset" class="select" '+(host?'disabled':'')+'><option value="">通用工位 · 扫码后选器械</option>'+options+'</select></label>'+
      '<div id="station-code" class="station-code"></div><p id="station-status" role="status">工位未启用</p>'+
      '<button class="button primary" id="station-end" hidden>结束本次连接并换码</button>'+
      '<button class="button primary" id="station-open">启用这台设备</button> <a id="station-link" class="button quiet" hidden>本次连接链接</a>'+
      '<p class="muted">请保持设备亮屏。每次扫码拍一组，连接后 90 秒内开始。结束录像会关闭镜头并换码。录像只存到训练者手机。</p></section>';
  }
  function mount(){
    byId('station-preset').onchange=event=>{
      if(host)return;
      preferredPreset=Object.hasOwn(presets,event.target.value)?event.target.value:'';
      try{localStorage.setItem(presetStorage,preferredPreset);}catch{}
    };
    byId('station-open').onclick=launchHost;
    if(host){byId('station-open').textContent='关闭工位';byId('station-open').className='button quiet';}
  }
  window.addEventListener('pagehide',()=>{closeHost();closeViewer();});
  document.addEventListener('visibilitychange',()=>{if(document.hidden && host)closeHost('切回页面后，请重新启用工位。');});
  const entrance=()=>location.protocol==='file:'?'<a class="button quiet" href="'+online+'#station">在线启用合作工位</a>':'<a class="button quiet" href="#station">设置工位摄像头</a>';
  return {readLink,view,mount,connect,closeViewer,closeHost,entrance,invited:()=>!!invitation,connected:()=>!!viewer};
})();


// Test-only camera input. The production recorder, storage, photo and
// analysis workers must handle the resulting stream without any test hooks.
(async()=>{
  const {Input,MP4,BlobSource,VideoSampleSink}=await import(new URL('/media-decode.mjs',location.origin).href);
  const input=new Input({formats:[MP4],source:new BlobSource(movie)});
  const track=await input.getPrimaryVideoTrack();
  // Decode this fixed ten-second test clip before starting the camera.
  // Copy samples out of the decoder's finite buffer pool. Rendering, pose
  // inference, encoding and subsequent replay still run in real time.
  // Android WebView decodes this MP4 into RGBX on the software emulator.
  // Pack its opaque pixels into the camera's 4:2:0 layout once, before the
  // test, instead of rendering every sample through an extra live canvas.
  function asCameraFrame(time,frame,data,layout){
    const {width:w,height:h}=frame.visibleRect;
    if(!['RGBX','RGBA','BGRX','BGRA'].includes(frame.format))
      return {time,data,init:{format:frame.format,layout,codedWidth:w,codedHeight:h}};
    if((w|h)&1)throw Error('Expected even camera frame dimensions');
    const n=w*h,yuv=new Uint8Array(n*3/2),r=frame.format[0]==='R'?0:2,b=2-r;
    const {stride,offset}=layout[0];
    // Limited-range BT.601. Average chroma over each 2 x 2 block.
    for(let y=0;y<h;y+=2)for(let x=0;x<w;x+=2){
      let rs=0,gs=0,bs=0;
      for(let j=0;j<2;j++)for(let i=0;i<2;i++){
        const p=offset+(y+j)*stride+(x+i)*4;
        const red=data[p+r],green=data[p+1],blue=data[p+b];
        yuv[(y+j)*w+x+i]=16+((66*red+129*green+25*blue+128)>>8);
        rs+=red;gs+=green;bs+=blue;
      }
      const c=n+y*w/4+x/2;
      yuv[c]=128+((-38*rs-74*gs+112*bs+512)>>10);
      yuv[c+n/4]=128+((112*rs-94*gs-18*bs+512)>>10);
    }
    return {time,data:yuv,init:{format:'I420',codedWidth:w,codedHeight:h,
      colorSpace:{matrix:'smpte170m',fullRange:false}}};
  }
  const frames=[];
  let next=0;
  for await (const sample of new VideoSampleSink(track).samples()){
    try{
      if(frames.length && sample.timestamp+1e-6<next)continue;
      if(frames.length)next+=1/15;
      const frame=sample.toVideoFrame();
      try{
        const data=new Uint8Array(frame.allocationSize());
        const layout=await frame.copyTo(data);
        frames.push(asCameraFrame(sample.timestamp,frame,data,layout));
      }finally{frame.close();}
    }finally{sample.close();}
  }
  input.dispose();
  if(frames.length!==151)throw Error('Unexpected camera sample count '+frames.length);
  let picture=frames[0];
  // Only fixture state, no camera frames or training records in test logs.
  window.cameraSteps=[];
  let previous;
  const changes=new MutationObserver(()=>{
    const approval=document.querySelector('#camera-confirm');
    if(!approval)return;
    const state=[approval.checked,approval.disabled,document.querySelector('#camera-status')?.textContent].join(' ');
    if(previous===state)return;
    previous=state;
    cameraSteps.push([Math.round(performance.now()),state]);
    if(cameraSteps.length>8)cameraSteps.shift();
  });
  changes.observe(document.querySelector('#camera-status'),{childList:true,subtree:true,characterData:true});
  // Present fresh buffers, even while the subject waits. Supply the same
  // YUV pixel layout a camera would send when the decoder exposes it.
  const camera=new MediaStreamTrackGenerator({kind:'video'});
  const writer=camera.writable.getWriter();
  const start=performance.now();
  const canvas=new OffscreenCanvas(picture.init.codedWidth,picture.init.codedHeight);
  const ctx=canvas.getContext('2d',{alpha:false});
  console.info('Fixture format',picture.init.format,picture.init.codedWidth,picture.init.codedHeight);
  // Keep presenting the same pose on fresh frames between sets.
  let idleWrite=null, performing=false;
  async function emit(){
    await writer.ready;
    const timestamp=Math.round((performance.now()-start)*1000);
    let copy=new VideoFrame(picture.data,{...picture.init,timestamp});
    try {
      if(window.testShift || !['I420','NV12'].includes(copy.format)){
        ctx.fillStyle='#202020';ctx.fillRect(0,0,canvas.width,canvas.height);
        ctx.drawImage(copy,window.testShift||0,0);
        copy.close();
        copy=new VideoFrame(canvas,{timestamp});
      }
      await writer.write(copy);
    }finally{copy.close();}
  }
  const tick=setInterval(()=>{
    if(performing || idleWrite || writer.desiredSize<=0)return;
    idleWrite=emit().catch(e=>window.testError=e.message).finally(()=>{idleWrite=null;});
  },66);
  navigator.mediaDevices.getUserMedia=async()=>new MediaStream([camera]);
  // Log the production encoder result without intercepting its output.
  const OriginalWorker=window.Worker;
  window.Worker=class extends OriginalWorker{
    constructor(path,...args){
      super(path,...args);
      if(!String(path).includes('photo-worker'))return;
      let stamp,observations=0;
      this.addEventListener('message',({data})=>{
        if('count' in data && ++observations<=5)setTimeout(()=>{
          const v=document.getElementById('live'),row=document.getElementById('training-photo');
          const q=v?.getVideoPlaybackQuality?.();
          console.info('Initial preview',Math.round(performance.now()),row?.dataset.matched,
            Math.round(1000*v?.currentTime),q?.totalVideoFrames,q?.droppedVideoFrames);
        },0);
        if('count' in data)console.info('Camera observation',Math.round(performance.now()),Math.round(performance.now()-stamp),data.count,!!data.match,data.inferenceMs==null?'preview':Math.round(data.inferenceMs));
      });
      const send=this.postMessage.bind(this);
      this.postMessage=(...args)=>{stamp=performance.now();send(...args);};
    }
  };
  const startRecorder=MediaRecorder.prototype.start;
  MediaRecorder.prototype.start=function(...args){
    this.addEventListener('error',e=>console.error('Recorder error',e.error.name,e.error.message));
    this.addEventListener('start',()=>{window.encodedType=this.mimeType;console.info('Recorder started',this.mimeType);});
    this.addEventListener('stop',()=>console.info('Recorder stopped',this.mimeType));
    console.info('Start capture',Math.round(performance.now()),document.querySelector('#training-photo').dataset.matched);
    return startRecorder.apply(this,args);
  };
  window.probeFormats=async()=>{
    const stream=document.querySelector('#live').srcObject;
    for(const mimeType of ['video/webm;codecs=vp8','video/webm;codecs=vp9','video/mp4;codecs=avc1.42E01E','video/webm;codecs=h264']){
      if(!MediaRecorder.isTypeSupported(mimeType)){ console.info('Unsupported',mimeType);continue; }
      await new Promise(done=>{
        const recorder=new MediaRecorder(stream,{mimeType});
        recorder.ondataavailable=e=>console.info('Probe',mimeType,e.data.size);
        recorder.onstop=done;
        recorder.start();
        setTimeout(()=>{if(recorder.state==='recording')recorder.stop();},1400);
      });
    }
    window.probed=true;
  };
  window.rewindSet=async()=>{
    window.finishedSet=false;
    picture=frames[0];
    window.rewound=true;
  };
  window.performSet=async(until=Infinity)=>{
    performing=true;
    try {
      await idleWrite;
      let sent=0, due=performance.now(), maxGap=0, last=due;
      const began=last;
      for(const sample of frames.slice(1)){
        if(sample.time>until)break;
        picture=sample;
        await new Promise(r=>setTimeout(r,Math.max(0,due-performance.now())));
        const now=performance.now();
        maxGap=Math.max(maxGap,now-last);
        last=now;
        due=Math.max(due+1000/15,now+50);
        await emit();
        sent++;
      }
      window.delivery={frames:sent,maxGap:Math.round(maxGap),ms:Math.round(performance.now()-began)};
    }finally{performing=false;}
    // Give the recorder a stable ending with the actual last camera frame.
    await new Promise(r=>setTimeout(r,400));
    window.finishedSet=true;
  };
  window.endCamera=()=>{
    clearInterval(tick);
    changes.disconnect();frames.length=0;picture=null;
  };
})().catch(e=>window.testError=e.message);

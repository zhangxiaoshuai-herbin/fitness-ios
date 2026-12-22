// Test-only camera input. The production recorder, storage, photo and
// analysis workers must handle the resulting stream without any test hooks.
(async()=>{
  const {Input,MP4,BlobSource,VideoSampleSink}=await import(new URL('/media-decode.mjs',location.origin).href);
  const input=new Input({formats:[MP4],source:new BlobSource(movie)});
  const track=await input.getPrimaryVideoTrack();
  let iterator=new VideoSampleSink(track).samples();
  const first=(await iterator.next()).value;
  let picture=first.toVideoFrame();
  first.close();
  // Present fresh buffers, even while the subject waits. Supply the same
  // YUV pixel layout a camera would send when the decoder exposes it.
  const camera=new MediaStreamTrackGenerator({kind:'video'});
  const writer=camera.writable.getWriter();
  const start=performance.now();
  const canvas=new OffscreenCanvas(picture.displayWidth,picture.displayHeight);
  const ctx=canvas.getContext('2d',{alpha:false});
  console.info('Fixture format',picture.format,picture.displayWidth,picture.displayHeight);
  // Keep the preview alive between sets. During the lift the decoder
  // drives this same writer, so a busy runner cannot silently advance
  // the source by several frames between two camera ticks.
  let idleWrite=null, performing=false;
  async function emit(){
    await writer.ready;
    const frame=picture.clone();
    const timestamp=Math.round((performance.now()-start)*1000);
    try {
      let copy;
      if(window.testShift){
        ctx.fillStyle='#202020';ctx.fillRect(0,0,canvas.width,canvas.height);
        ctx.drawImage(frame,window.testShift,0);
        copy=new VideoFrame(canvas,{timestamp});
      }else if(['I420','NV12'].includes(frame.format)){
        const raw=new Uint8Array(frame.allocationSize());
        const layout=await frame.copyTo(raw);
        copy=new VideoFrame(raw,{format:frame.format,layout,codedWidth:frame.visibleRect.width,
          codedHeight:frame.visibleRect.height,timestamp});
      }else{
        ctx.drawImage(frame,0,0);
        copy=new VideoFrame(canvas,{timestamp});
      }
      try { await writer.write(copy); }
      finally { copy.close(); }
    }finally{frame.close();}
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
      let stamp;
      this.addEventListener('message',({data})=>{
        if('count' in data)console.info('Camera observation',Math.round(performance.now()),Math.round(performance.now()-stamp),data.count,!!data.match);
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
    iterator=new VideoSampleSink(track).samples();
    const frame=(await iterator.next()).value;
    picture.close();
    picture=frame.toVideoFrame();
    frame.close();
    window.rewound=true;
  };
  window.performSet=async(until=Infinity)=>{
    performing=true;
    try {
      await idleWrite;
      let next=0, frames=0, due=performance.now(), maxGap=0, last=due;
      const began=last;
      for await(const sample of iterator){
        if(sample.timestamp>until){sample.close();break;}
        if(sample.timestamp+1e-6<next){sample.close();continue;}
        next+=1/15;
        picture.close();
        picture=sample.toVideoFrame();
        sample.close();
        await new Promise(r=>setTimeout(r,Math.max(0,due-performance.now())));
        const now=performance.now();
        maxGap=Math.max(maxGap,now-last);
        last=now;
        due=Math.max(due+1000/15,now+50);
        await emit();
        frames++;
      }
      window.delivery={frames,maxGap:Math.round(maxGap),ms:Math.round(performance.now()-began)};
    }finally{performing=false;}
    // Give the recorder a stable ending with the actual last camera frame.
    await new Promise(r=>setTimeout(r,400));
    window.finishedSet=true;
  };
  window.endCamera=()=>{
    clearInterval(tick);
    picture.close();
    input.dispose();
  };
})().catch(e=>window.testError=e.message);

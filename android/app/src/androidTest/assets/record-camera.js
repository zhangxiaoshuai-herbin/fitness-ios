// Test-only camera input. The production recorder, storage, photo and
// analysis workers must handle the resulting stream without any test hooks.
(async()=>{
  const {Input,MP4,BlobSource,VideoSampleSink}=await import('./media-decode.mjs');
  const input=new Input({formats:[MP4],source:new BlobSource(movie)});
  const track=await input.getPrimaryVideoTrack();
  const iterator=new VideoSampleSink(track).samples();
  const first=(await iterator.next()).value;
  let picture=first.toVideoFrame();
  first.close();
  const camera=new MediaStreamTrackGenerator({kind:'video'});
  const writer=camera.writable.getWriter();
  navigator.mediaDevices.getUserMedia=async()=>new MediaStream([camera]);
  const start=performance.now();
  const tick=setInterval(()=>{
    if(writer.desiredSize>0){
      const copy=new VideoFrame(picture,{timestamp:Math.round((performance.now()-start)*1000)});
      writer.write(copy).catch(e=>window.testError=e.message);
    }
  },40);
  window.performSet=async()=>{
    const began=performance.now();
    for await(const sample of iterator){
      await new Promise(r=>setTimeout(r,Math.max(0,began+1000*sample.timestamp-performance.now())));
      picture.close();
      picture=sample.toVideoFrame();
      sample.close();
    }
    window.finishedSet=true;
  };
  window.endCamera=()=>{
    clearInterval(tick);
    picture.close();
    input.dispose();
  };
})().catch(e=>window.testError=e.message);

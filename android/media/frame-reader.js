'use strict';

// Decode only the local Blob the user has selected. Never send a URL or
// samples out of the application. VideoSampleSink keeps the presentation
// order even when the compressed stream contains reordered frames.
(() => {
  const legacy = window.trainingSequence;

  const decoder=()=>import('./media-decode.mjs');

  async function primary(input,video){
    const track=await input.getPrimaryVideoTrack();
    if(!track || !await track.canDecode())throw Error('decoder');
    const [width,height,start]=await Promise.all([
      track.getDisplayWidth(),track.getDisplayHeight(),track.getFirstTimestamp()
    ]);
    if(width!==video.videoWidth || height!==video.videoHeight ||
        !Number.isFinite(start) || Math.abs(start)>.05)throw Error('timeline');
    return track;
  }

  function reader(video, canvas, end, signal, blob, from) {
    let input, iterator, sink, stopped=false, next=1, pending, slow;
    const ctx=canvas.getContext('2d',{alpha:false,willReadFrequently:true});
    function stop() {
      if(stopped)return;
      stopped=true;
      signal.removeEventListener('abort',stop);
      pending?.(null);
      iterator?.return().catch(()=>{});
      input?.dispose();
    }
    signal.addEventListener('abort',stop,{once:true});

    function* targets() {
      for(let k=1;from+k/8<end-.002;k++)yield Math.min(from+k/8+1/96,end-.0002);
    }
    async function open(){
      const {Input,MP4,QTFF,WEBM,MATROSKA,BlobSource,VideoSampleSink}=await decoder();
      if(stopped)return;
      input=new Input({formats:[MP4,QTFF,WEBM,MATROSKA],source:new BlobSource(blob)});
      const track=await primary(input,video);
      if(!stopped){
        sink=new VideoSampleSink(track);
        iterator=sink.samplesAtTimestamps(targets());
      }
    }
    async function take(t,retry){
      if(!iterator)await open();
      if(stopped)return null;
      // The next grid point may already have been read ahead. Re-decode
      // the requested timestamp from this same blob without consuming it.
      const sample=retry?await sink.getSample(Math.min(t+1/96,end-.0002)):(await iterator.next()).value;
      if(!sample)throw Error('frame');
      try {
        if(stopped)return null;
        const target=Math.min(t+1/96,end-.0002);
        if(!Number.isFinite(sample.timestamp) || sample.timestamp>target+.002 ||
            target-sample.timestamp>.085)throw Error('timestamp');
        sample.draw(ctx,0,0,canvas.width,canvas.height);
        const image=await createImageBitmap(canvas);
        if(!stopped)return image;
        image.close();
        return null;
      } finally { sample.close(); }
    }
    const read=async t=>{
      if(signal.aborted)return null;
      const delta=from+next/8-t;
      const retry=delta>.0001;
      if(!stopped && retry && (!sink || !sink.getSample || t<from || delta>.2501))return null;
      if(!stopped && delta<-.0001)stop();
      if(!stopped){
        let timer;
        const timeout=new Promise(resolve=>{
          pending=resolve;
          timer=setTimeout(stop,iterator?1800:4200);
        });
        const image=await Promise.race([take(t,retry).catch(error=>{
          if(!stopped)console.warn('Video decoder fallback',error?.name || 'unavailable');
          return null;
        }),timeout]);
        clearTimeout(timer);
        pending=null;
        if(image && !signal.aborted && !stopped){
          if(!retry)next++;
          return image;
        }
        image?.close();
        // Failed random access falls back to an exact player seek. Do not
        // let a queued playback frame for another time satisfy this retry.
        if(retry)return null;
        stop();
      }
      if(signal.aborted)return null;
      slow??=legacy(video,canvas,end,signal);
      return slow?.(t)??null;
    };
    // WebM from MediaRecorder can end with a real sample whose PTS
    // equals the reported duration. A paused HTML seek cannot reach it.
    // Only probe an unfinished return, never extend a selected range.
    read.terminal=async last=>{
      if(signal.aborted || end!==video.duration || !Number.isFinite(last) ||
          end-last<.04 || end-last>.13 || !/^video\/webm(?:;|$)/i.test(blob.type))return null;
      let local,expired=false,timer;
      const cancel=()=>{expired=true;local?.dispose();local=null;};
      const probe=async()=>{
        const {Input,WEBM,BlobSource,VideoSampleSink}=await decoder();
        if(expired)return null;
        local=new Input({formats:[WEBM],source:new BlobSource(blob)});
        const track=await primary(local,video);
        if(expired)return null;
        const tail=new VideoSampleSink(track);
        const prior=await tail.getSample(last+1/96);
        if(!prior)return null;
        let final;
        try {
          if(expired || !(Math.abs(prior.timestamp-last)<=.075))return null;
          final=await tail.getSample(end);
          if(expired || !final || !(Math.abs(final.timestamp-end)<.0005) ||
              !(Math.abs(prior.timestamp+prior.duration-final.timestamp)<.002) ||
              !(final.timestamp-prior.timestamp>=.04 && final.timestamp-prior.timestamp<=.21))return null;
          // The fallback player may already have presented the last frame.
          // Compare the actual analyzed pixels with both decoded samples.
          const {width:w,height:h}=canvas;
          const pixels=()=>ctx.getImageData(0,0,w,h).data;
          const seen=pixels();
          prior.draw(ctx,0,0,w,h);
          const before=pixels();
          final.draw(ctx,0,0,w,h);
          const after=pixels();
          let changed=0,matched=0;
          for(let i=1;i<seen.length;i+=4){
            if(Math.abs(before[i]-after[i])<16)continue;
            changed++;
            if(Math.abs(seen[i]-before[i])<=6)matched++;
          }
          if(changed<Math.max(32,w*h*.0005) || matched<.8*changed)return null;
          const image=await createImageBitmap(canvas);
          if(!expired)return {time:final.timestamp,image};
          image.close();
          return null;
        } finally {prior.close();final?.close();}
      };
      let stopProbe;
      const timeout=new Promise(resolve=>{
        stopProbe=()=>{cancel();resolve(null);};
        signal.addEventListener('abort',stopProbe,{once:true});
        timer=setTimeout(stopProbe,2200);
      });
      try {return await Promise.race([probe().catch(()=>null),timeout]);}
      finally {
        signal.removeEventListener('abort',stopProbe);
        clearTimeout(timer);cancel();
      }
    };
    return read;
  }

  window.trainingSequence=(video,canvas,end,signal,blob,from)=>{
    if(!video.muted || signal.aborted)return;
    if(typeof VideoDecoder!=='function' || !(blob instanceof Blob) || !blob.size ||
        !Number.isFinite(from) || !(end>from && end-from<=180.2))
      return legacy(video,canvas,end,signal);
    return reader(video,canvas,end,signal,blob,from);
  };
})();

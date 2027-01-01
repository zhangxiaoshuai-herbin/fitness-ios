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

  // MediaRecorder can omit all four colour fields. Give untagged VP8
  // analysis frames the same limited-range BT.709 interpretation on each
  // device. Never override even a partial colour declaration from the file.
  const standard={matrix:'bt709',primaries:'bt709',transfer:'bt709',fullRange:false};
  async function untagged(track,blob){
    if(!/^video\/webm(?:;|$)/i.test(blob.type) || typeof VideoFrame!=='function')return false;
    try{
      const spec=await track.getDecoderConfig?.();
      return spec?.codec==='vp8' && Object.keys(standard).every(key=>spec.colorSpace?.[key]==null);
    }catch{return false;}
  }
  async function paint(sample,ctx,w,h,video,normalize,active){
    if(normalize && sample.toVideoFrame && !sample.rotation && !sample.flip){
      let frame,corrected;
      try{
        frame=sample.toVideoFrame();
        const r=frame.visibleRect;
        // copyTo() returns the visible planes, including their actual strides.
        // Preserve native rotation, rescaling and other pixel formats.
        if(frame.format==='I420' && r && !frame.rotation && !frame.flip &&
            r.width===frame.displayWidth && r.height===frame.displayHeight &&
            r.width===video.videoWidth && r.height===video.videoHeight &&
            r.width<=1280 && r.height<=1280 &&
            Object.keys(standard).some(k=>frame.colorSpace?.[k]!==standard[k])){
          const bytes=new Uint8Array(frame.allocationSize());
          const layout=await frame.copyTo(bytes);
          if(!active())return;
          corrected=new VideoFrame(bytes,{format:'I420',codedWidth:r.width,codedHeight:r.height,
            timestamp:frame.timestamp,layout,colorSpace:standard});
          ctx.drawImage(corrected,0,0,w,h);
          return;
        }
      }catch{
        // Some hardware frames can only be drawn directly.
      }finally{corrected?.close();frame?.close();}
    }
    if(active())sample.draw(ctx,0,0,w,h);
  }

  // A review mark labels an 8 Hz grid point. The pose was decoded
  // slightly inside that interval. At a long frame boundary the picture
  // active at the grid point itself can be a different, stale sample.
  const observationTime=(t,end)=>Math.min(t+1/96,end-.0002);

  function reader(video, canvas, end, signal, blob, from) {
    let input, iterator, sink, normalize, stopped=false, next=1, pending, slow;
    const ctx=canvas.getContext('2d',{alpha:false,willReadFrequently:true});
    const webm=/^video\/webm(?:;|$)/i.test(blob.type);
    const stamps=new WeakMap();
    function remember(image,sample){
      if(webm)stamps.set(image,{pts:sample.timestamp,duration:sample.duration});
    }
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
      for(let k=1;from+k/8<end-.002;k++)yield observationTime(from+k/8,end);
    }
    async function open(){
      const {Input,MP4,QTFF,WEBM,MATROSKA,BlobSource,VideoSampleSink}=await decoder();
      if(stopped)return;
      input=new Input({formats:[MP4,QTFF,WEBM,MATROSKA],source:new BlobSource(blob)});
      const track=await primary(input,video);
      normalize=await untagged(track,blob);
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
      const sample=retry?await sink.getSample(observationTime(t,end)):(await iterator.next()).value;
      if(!sample)throw Error('frame');
      try {
        if(stopped)return null;
        const target=observationTime(t,end);
        if(!Number.isFinite(sample.timestamp) || sample.timestamp>target+.002 ||
            sample.timestamp<0)throw Error('timestamp');
        // A variable-rate recording can display one frame at several grid
        // points. Keep decoding in presentation order when that is verified
        // by the container. The worker consumes this sample only once.
        if(target-sample.timestamp>.085 && !(webm && Number.isFinite(sample.duration) &&
            sample.duration>0 && target<sample.timestamp+sample.duration+.002))throw Error('timestamp');
        await paint(sample,ctx,canvas.width,canvas.height,video,normalize,()=>!stopped);
        if(stopped)return null;
        const image=await createImageBitmap(canvas);
        if(!stopped){remember(image,sample);return image;}
        image.close();
        return null;
      } finally { sample.close(); }
    }
    const regular=async t=>{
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
    // When WebM ends exactly on a frame, HTML seeks can deliver the
    // wrong picture for the previous grid point. Decode both pictures
    // together. Only offer the terminal sample if its immediate neighbor
    // actually supplied the final grid point, never after a retry.
    let terminal;
    const discard=()=>{terminal?.image.close();terminal=null;};
    signal.addEventListener('abort',discard,{once:true});
    async function pair(last){
      let local,expired=false,timer;
      const cancel=()=>{expired=true;local?.dispose();local=null;};
      const probe=async()=>{
        const {Input,WEBM,BlobSource,VideoSampleSink}=await decoder();
        if(expired)return null;
        local=new Input({formats:[WEBM],source:new BlobSource(blob)});
        const track=await primary(local,video);
        const adjust=await untagged(track,blob);
        if(expired)return null;
        const tail=new VideoSampleSink(track);
        const prior=await tail.getSample(observationTime(last,end));
        if(!prior)return null;
        let final,before,after;
        try {
          if(expired || !(Math.abs(prior.timestamp-last)<=.055))return null;
          final=await tail.getSample(end+.0004);
          if(expired || !final || !(Math.abs(final.timestamp-end)<.0005) ||
              !(Math.abs(prior.timestamp+prior.duration-final.timestamp)<.002) ||
              !(final.timestamp-prior.timestamp>=.04 && final.timestamp-prior.timestamp<=.21))return null;
          const {width:w,height:h}=canvas;
          await paint(prior,ctx,w,h,video,adjust,()=>!expired);
          if(expired)return null;
          const a=ctx.getImageData(0,0,w,h).data;
          before=await createImageBitmap(canvas);
          if(expired)return null;
          await paint(final,ctx,w,h,video,adjust,()=>!expired);
          if(expired)return null;
          const b=ctx.getImageData(0,0,w,h).data;
          let changed=0;
          for(let i=1;i<a.length;i+=4)if(Math.abs(a[i]-b[i])>=16)changed++;
          if(changed<Math.max(32,w*h*.0005))return null;
          after=await createImageBitmap(canvas);
          if(expired)return null;
          remember(before,prior);remember(after,final);
          const result={before,after,time:final.timestamp};
          before=after=null;
          return result;
        } finally {prior.close();final?.close();before?.close();after?.close();}
      };
      let stopProbe;
      const timeout=new Promise(resolve=>{
        stopProbe=()=>{cancel();resolve(null);};
        signal.addEventListener('abort',stopProbe,{once:true});
        timer=setTimeout(stopProbe,3000);
      });
      try {return await Promise.race([probe().catch(()=>null),timeout]);}
      finally {
        signal.removeEventListener('abort',stopProbe);
        clearTimeout(timer);cancel();
      }
    }
    const read=async t=>{
      if(signal.aborted)return null;
      discard();
      if(end===video.duration && end-t>=.055 && end-t<=.127 &&
          Math.abs((t-from)*8-Math.round((t-from)*8))<.00001 &&
          /^video\/webm(?:;|$)/i.test(blob.type)){
        const frames=await pair(t);
        if(frames){
          if(signal.aborted){frames.before.close();frames.after.close();return null;}
          terminal={last:t,time:frames.time,image:frames.after};
          return frames.before;
        }
      }
      return regular(t);
    };
    read.stamp=image=>stamps.get(image);
    read.terminal=last=>{
      if(!terminal || terminal.last!==last || signal.aborted)return null;
      const {time,image}=terminal;
      terminal=null;
      return {time,image};
    };
    return read;
  }

  // A WebView seek can finish while drawImage still sees the old picture.
  // Use a presentation-timestamped sample for each side of a comparison.
  window.trainingCompareReader=(video,blob,signal)=>{
    if(!(blob instanceof Blob) || !blob.size || typeof VideoDecoder!=='function')return;
    let input,sink,normalize,closed=false;
    const stop=()=>{
      closed=true;
      signal.removeEventListener('abort',stop);
      input?.dispose();input=null;
    };
    if(signal.aborted)return;
    signal.addEventListener('abort',stop,{once:true});
    async function draw(canvas,time,target){
      if(!sink){
        const {Input,MP4,QTFF,WEBM,MATROSKA,BlobSource,VideoSampleSink}=await decoder();
        if(closed)throw Error('cancelled');
        input=new Input({formats:[MP4,QTFF,WEBM,MATROSKA],source:new BlobSource(blob)});
        const track=await primary(input,video);
        normalize=await untagged(track,blob);
        if(closed)throw Error('cancelled');
        sink=new VideoSampleSink(track);
      }
      if(closed)throw Error('cancelled');
      const sample=await sink.getSample(target);
      if(!sample)throw Error('missing frame');
      try {
        const pts=sample.timestamp;
        if(closed || !Number.isFinite(pts) || pts<0 || pts>target+.002 || time-pts>.21 ||
            (sample.duration>0 && pts+sample.duration<target-.002))throw Error('timestamp');
        const ctx=canvas.getContext('2d',{alpha:false});
        await paint(sample,ctx,canvas.width,canvas.height,video,normalize,()=>!closed);
        if(closed)throw Error('cancelled');
        canvas.dataset.pts=String(Math.round(pts*1000));
      } finally {sample.close();}
    }
    return async (canvas,time,anchorEnd)=>{
      if(closed || !Number.isFinite(time) || time<0 || time>video.duration)throw Error('range');
      let timer;
      const timeout=new Promise((_,reject)=>{
        timer=setTimeout(()=>{stop();reject(Error('decoder timeout'));},6000);
      });
      // Only marked poses use the analysis offset. Manual scrubbing
      // and MP4 playback retain exact seeks. Never go past a trim.
      // Unindexed MediaRecorder clips can report Infinity until first playback.
      const target=typeof anchorEnd==='number' && anchorEnd>time && /^video\/webm(?:;|$)/i.test(blob.type)
        ? Math.max(time,observationTime(time,Math.min(video.duration,anchorEnd))) : time;
      try{await Promise.race([draw(canvas,time,target),timeout]);}
      finally{clearTimeout(timer);}
    };
  };

  window.trainingSequence=(video,canvas,end,signal,blob,from)=>{
    if(!video.muted || signal.aborted)return;
    if(typeof VideoDecoder!=='function' || !(blob instanceof Blob) || !blob.size ||
        !Number.isFinite(from) || !(end>from && end-from<=180.2))
      return legacy(video,canvas,end,signal);
    return reader(video,canvas,end,signal,blob,from);
  };
})();

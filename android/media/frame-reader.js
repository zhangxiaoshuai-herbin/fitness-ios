'use strict';

// Decode only the local Blob the user has selected. Never send a URL or
// samples out of the application. VideoSampleSink keeps the presentation
// order even when the compressed stream contains reordered frames.
(() => {
  const legacy = window.trainingSequence;

  function reader(video, canvas, end, signal, blob, from) {
    let input, iterator, stopped=false, next=1, pending, slow;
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
      const {Input,MP4,QTFF,WEBM,MATROSKA,BlobSource,VideoSampleSink}=await import('./media-decode.mjs');
      if(stopped)return;
      input=new Input({formats:[MP4,QTFF,WEBM,MATROSKA],source:new BlobSource(blob)});
      const track=await input.getPrimaryVideoTrack();
      if(!track || !await track.canDecode())throw Error('decoder');
      const [width,height,start]=await Promise.all([
        track.getDisplayWidth(),track.getDisplayHeight(),track.getFirstTimestamp()
      ]);
      // Leave edited timelines, unexpected tracks and mismatched metadata
      // to the player that supplied the confirmation picture.
      if(width!==video.videoWidth || height!==video.videoHeight ||
          !Number.isFinite(start) || Math.abs(start)>.05)throw Error('timeline');
      if(!stopped)iterator=new VideoSampleSink(track).samplesAtTimestamps(targets());
    }
    async function take(t){
      if(!iterator)await open();
      if(stopped)return null;
      const {value:sample}=await iterator.next();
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
    return async t=>{
      if(signal.aborted)return null;
      if(!stopped){
        // Retries use the original seek path. A frame prefetched before
        // a retry can be discarded, so the same grid time may recur.
        if(t<from+next/8-.0001)return null;
        if(Math.abs(t-from-next/8)>.0001)stop();
      }
      if(!stopped){
        let timer;
        const timeout=new Promise(resolve=>{
          pending=resolve;
          timer=setTimeout(stop,iterator?1800:4200);
        });
        const image=await Promise.race([take(t).catch(error=>{
          if(!stopped)console.warn('Video decoder fallback',error?.name || 'unavailable');
          return null;
        }),timeout]);
        clearTimeout(timer);
        pending=null;
        if(image && !signal.aborted && !stopped){
          next++;
          return image;
        }
        image?.close();
        stop();
      }
      if(signal.aborted)return null;
      slow??=legacy(video,canvas,end,signal);
      return slow?.(t)??null;
    };
  }

  window.trainingSequence=(video,canvas,end,signal,blob,from)=>{
    if(!video.muted || signal.aborted)return;
    if(typeof VideoDecoder!=='function' || !(blob instanceof Blob) || !blob.size ||
        !Number.isFinite(from) || !(end>from && end-from<=180.2))
      return legacy(video,canvas,end,signal);
    return reader(video,canvas,end,signal,blob,from);
  };
})();

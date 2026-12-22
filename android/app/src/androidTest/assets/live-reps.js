// Instrumentation only. Feed the shipping worker actual decoded training
// frames at video timestamps. This measures neither wall time nor speech.
(async()=>{
  // Instrumentation runs through WebView.evaluateJavascript, whose script
  // URL can be about:blank. Resolve modules from the app document itself.
  const asset=name=>new URL(name,document.baseURI).href;
  const worker=new Worker(asset('./photo-worker.js'));
  const canvas=document.createElement('canvas');
  canvas.width=720;canvas.height=406;
  const ctx=canvas.getContext('2d',{alpha:false});
  const request=(data,image)=>new Promise((resolve,reject)=>{
    const id=setTimeout(()=>reject(Error('worker timeout')),45000);
    worker.onmessage=({data})=>{
      clearTimeout(id);
      if(data.failed)reject(Error('pose worker failed'));
      else resolve(data);
    };
    worker.onerror=e=>{clearTimeout(id);reject(Error(e.message));};
    worker.postMessage({...data,image},image?[image]:[]);
  });
  let check;
  const {Input,MP4,BlobSource,VideoSampleSink}=await import(asset('./media-decode.mjs'));
  async function run(blob,first,end,token){
    const input=new Input({formats:[MP4],source:new BlobSource(blob)});
    const result={lost:null,events:[],samples:0};
    try{
      const track=await input.getPrimaryVideoTrack();
      const start=await track.getFirstTimestamp();
      const sink=new VideoSampleSink(track);
      const times=[];
      for(let i=first;i<end;i+=3)times.push(Math.max(start+.0001,(i+.25)/24));
      for await(const sample of sink.samplesAtTimestamps(times)){
        const i=first+3*result.samples;
        if(!sample)throw Error('missing picture '+i);
        try {
          if(Math.abs(sample.timestamp-i/24)>.044)throw Error('unexpected sample time '+sample.timestamp);
          sample.draw(ctx,0,0,720,406);
        }finally{sample.close();}
        if(!check){
          const shot=await request({},await createImageBitmap(canvas));
          if(shot.options.length!==1||!shot.options[0].cue)throw Error('no reference');
          check=shot.options[0].cue;
        }
        const row=await request({check,clock:i/24,allowRetry:true,coach:{token,kind:'squat'}},
          await createImageBitmap(canvas));
        if(!row.match||row.count!==1)result.lost??=i;
        if(row.coach)result.events.push([i,row.coach.issue,row.coach.token]);
        result.samples++;
      }
      if(result.samples!==times.length)throw Error('short replay');
      return result;
    }finally{input.dispose();}
  }
  try{
    await request({});
    const clean=await run(window.cleanSet,0,239,1);
    const crossing=await run(window.crossingSet,84,155,2);
    const pair=await run(window.sameOutfit,0,168,3);
    const ok=clean.lost==null && clean.events.length===3 &&
      clean.events.every(([frame,issue,token],n)=>!issue && token===1 && Math.abs(frame-[75,147,221][n])<=6) &&
      [crossing,pair].every(r=>r.lost!=null && !r.events.length);
    return {clean,crossing,pair,ok};
  }finally{worker.terminate();}
})().then(result=>window.voiceCheck=result,e=>window.voiceCheck={error:String(e)});

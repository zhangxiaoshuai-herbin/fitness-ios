'use strict';
const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const path = require('node:path');
const source = fs.readFileSync(path.join(__dirname,'../media/frame-reader.js'),'utf8');
const script = source.replace("import('./media-decode.mjs')","Promise.resolve(api)");
assert.notEqual(script,source);

function setup(opts={}) {
  const log={opens:0,closes:0,freed:0,seeks:[],frames:[],targets:[],returns:0};
  const {track,sample,VideoFrame,drawImage,videoWidth=720,videoHeight=406}=opts.media??{};
  const controller=new AbortController();
  const window={VideoFrame,trainingSequence:()=>async t=>{log.seeks.push(t);return 'legacy';}};
  const asset=new Blob(['sample'],{type:opts.type??'video/webm'});
  const api={
    BlobSource:class {constructor(blob){assert.equal(blob,asset);}},
    Input:class {
      constructor(){log.opens++;}
      getPrimaryVideoTrack(){
        return {...track,canDecode:async()=>opts.support!==false,getDisplayWidth:()=>opts.width??videoWidth,
          getDisplayHeight:()=>videoHeight,getFirstTimestamp:()=>opts.start??0};
      }
      dispose(){log.closes++;}
    },
    VideoSampleSink:class {
      constructor(){
        if(opts.random)this.getSample=async target=>{
          log.random??=[];
          log.random.push(target);
          if(opts.random==='fail')throw Error('unsupported seek');
          if(opts.random==='block')await opts.block;
          return {...sample,timestamp:target-(opts.random==='stale' ? .2 : .01),
              draw(ctx,x,y,w,h){log.frames.push([target,x,y,w,h]);},
              close(){log.freed++;}};
        };
      }
      async getSample(target){
        if(opts.hang)await opts.hang;
        const terminal=target>=10;
        return {...sample,
          timestamp:terminal?(opts.final??10):(opts.prior??9.87),duration:terminal?0:.13,
          draw(ctx){ctx.level=terminal?(opts.level??180):60;},
          close(){log.freed++;}
        };
      }
      samplesAtTimestamps(points) {
        return {
          async next(){
            const {value:target}=points.next();
            log.targets.push(target);
            if(opts.hang)await opts.hang;
            if(opts.fail)throw Error('bad sample');
            if(opts.empty)return {value:null};
            return {value:{...sample,timestamp:target+(opts.offset??-.01),duration:opts.durationAtTarget,
              draw(ctx,x,y,w,h){log.frames.push([target,x,y,w,h]);},
              close(){log.freed++;}
            }};
          },
          async return(){log.returns++;}
        };
      }
    }
  };
  vm.runInNewContext(script,{api,window,Blob,VideoFrame,VideoDecoder:opts.missing?undefined:class {},
    createImageBitmap:async()=>({n:log.frames.length,close(){log.bitmapClosed=true;}}),
    clearTimeout,setTimeout:(fn,ms)=>setTimeout(fn,opts.timeout??ms)});
  const video={duration:opts.duration??10,muted:true,videoWidth,videoHeight};
  const ctx={drawImage,level:opts.seen??60,getImageData(){return {data:new Uint8Array(512).fill(this.level)};}};
  const canvas={width:360,height:203,getContext:()=>ctx};
  const read=window.trainingSequence(video,canvas,10,controller.signal,asset,opts.from??0);
  return {read,log,controller,canvas,compare:()=>window.trainingCompareReader(video,asset,controller.signal)};
}

test('decodes the chosen range in presentation order, closes samples and disposes once',async()=>{
  const {read,log,controller}=setup({from:3});
  assert.equal(log.opens,0);
  assert.equal((await read(3.125)).n,1);
  assert.equal((await read(3.25)).n,2);
  assert.deepEqual(log.targets,[3.125+1/96,3.25+1/96]);
  assert.deepEqual(log.frames[1].slice(1),[0,0,360,203]);
  assert.equal(log.freed,2);
  controller.abort();
  assert.equal(await read(3.375),null);
  assert.equal(log.returns,1);
  assert.equal(log.closes,1);
  assert.deepEqual(log.seeks,[]);
});

test('an earlier identity retry and discarded prefetch do not advance the direct reader',async()=>{
  const {read,log,controller}=setup();
  await read(.125);
  await read(.25);
  assert.equal(await read(.125+1/24),null);
  assert.equal(await read(.25),null);
  assert.equal((await read(.375)).n,3);
  assert.equal(log.targets.length,3);
  assert.deepEqual(log.seeks,[]);
  controller.abort();
});

test('identity retries and a discarded prefetch use exact timestamps without consuming the next grid frame',async()=>{
  const {read,log,controller}=setup({random:true,from:3});
  await read(3.125);
  await read(3.25);
  for(const t of [3.125+1/24,3.125+2/24,3.25])assert.ok(await read(t));
  assert.equal(await read(2.96),null);
  assert.equal((await read(3.375)).n,6);
  assert.deepEqual(log.random,[3.125+1/24+1/96,3.125+2/24+1/96,3.25+1/96]);
  assert.deepEqual(log.targets,[3.125+1/96,3.25+1/96,3.375+1/96]);
  assert.equal(log.freed,6);
  assert.equal(log.opens,1);
  controller.abort();
});
test('an inaccessible or stale retry requests a player seek and never replaces the subsequent frame',async()=>{
  for(const random of ['fail','stale']){
    const {read,log,controller}=setup({random});
    await read(.125);
    assert.equal(await read(.125+1/24),null);
    assert.equal((await read(.25)).n,2);
    assert.equal(log.freed,random==='fail'?2:3);
    assert.deepEqual(log.seeks,[]);
    controller.abort();
  }
});
test('cancel during a second look releases the late sample without drawing it',async()=>{
  let done;
  const block=new Promise(resolve=>done=resolve);
  const {read,log,controller}=setup({random:'block',block});
  await read(.125);
  const retry=read(.125+1/24);
  controller.abort();
  assert.equal(await retry,null);
  done();
  await new Promise(resolve=>setImmediate(resolve));
  assert.equal(log.frames.length,1);
  assert.equal(log.freed,2);
  assert.equal(log.closes,1);
});

test('unsupported decoders, edited tracks and missing or stale samples retry the same timestamp once',async()=>{
  for(const opts of [{missing:true},{support:false},{start:.5},{width:721},{fail:true},
                      {empty:true},{offset:-.1},{offset:.016},{offset:NaN}]) {
    const {read,log,controller}=setup(opts);
    assert.equal(await read(.125),'legacy');
    assert.equal(await read(.25),'legacy');
    assert.deepEqual(log.seeks,[.125,.25]);
    assert.equal(log.frames.length,0);
    assert.equal(log.opens,opts.missing?0:1);
    assert.equal(log.closes,log.opens);
    if('offset' in opts)assert.equal(log.freed,1);
    controller.abort();
  }
});

test('a stalled decoder cannot pin the review or paint over the fallback frame',async()=>{
  for(const cancel of [true,false]){
    let done;
    const hang=new Promise(resolve=>{done=resolve;});
    const {read,log,controller}=setup({hang,timeout:cancel?500:15});
    const pending=read(.125);
    await new Promise(resolve=>setImmediate(resolve));
    if(cancel)controller.abort();
    assert.equal(await pending,cancel?null:'legacy');
    done();
    await new Promise(resolve=>setImmediate(resolve));
    assert.equal(log.freed,1);
    assert.equal(log.frames.length,0);
    assert.equal(log.closes,1);
    assert.equal(log.seeks.length,cancel?0:1);
  }
});

test('the terminal sample must be new and consecutive with the directly decoded grid image',async()=>{
  const {read,controller,log}=setup();
  assert.equal(read.terminal(9.875),null);
  const prior=await read(9.875);
  assert.equal(prior.n,0);
  prior.close();
  const frame=read.terminal(9.875);
  assert.equal(read.terminal(9.875),null);
  assert.equal(frame.time,10);
  frame.image.close();
  controller.abort();
  assert.equal(log.freed,2);
  assert.equal(log.closes,1);
  for(const opts of [{level:60},{prior:10},{prior:9.84},{final:9.96},
      {duration:11},{type:'video/mp4'},{width:700},{start:NaN},{start:1},{support:false}]){
    const {read,controller,log}=setup(opts);
    assert.equal(await read(9.875),"legacy");
    assert.equal(read.terminal(9.875),null,JSON.stringify(opts));
    assert.equal(await read.terminal(9.99),null);
    assert.equal(await read.terminal(9.5),null);
    controller.abort();
    assert.equal(log.opens,log.closes);
    assert.deepEqual(log.seeks,[9.875]);
  }
});

test('abort or timeout releases a terminal probe even if the codec responds late',async()=>{
  for(const cancel of [true,false]){
    let release;
    const hang=new Promise(r=>release=r);
    const {read,controller,log}=setup({hang,timeout:cancel?600:20});
    const result=read(9.875);
    await new Promise(resolve=>setImmediate(resolve));
    if(cancel)controller.abort();
    assert.equal(await result,cancel?null:"legacy");
    assert.equal(read.terminal(9.875),null);
    release();
    await new Promise(resolve=>setImmediate(resolve));
    assert.equal(log.closes,1);
    assert.equal(log.freed,1);
    assert.equal(log.frames.length,0);
    controller.abort();
  }
});

test('comparison paints the requested sample and records its actual presentation time',async()=>{
  const {compare,controller,log}=setup({random:'good'});
  const draw=compare(),canvas={width:360,height:203,dataset:{},getContext:()=>({})};
  await draw(canvas,1.875);
  assert.equal(canvas.dataset.pts,'1865');
  await draw(canvas,8.25);
  assert.equal(canvas.dataset.pts,'8240');
  assert.deepEqual(log.random,[1.875,8.25]);
  assert.equal(log.frames.length,2);
  assert.equal(log.freed,2);
  controller.abort();
  assert.equal(log.closes,1);
  await assert.rejects(draw(canvas,2));
});

test('WebM anchors use the same picture as inference without shifting manual seeks or crossing the trim',async()=>{
  for(const type of ['video/webm;codecs=vp8','video/mp4']){
    const {compare,controller,log}=setup({random:'good',type});
    const canvas={width:360,height:203,dataset:{},getContext:()=>({})};
    const draw=compare();
    await draw(canvas,4.935,Infinity);
    await draw(canvas,4.935,9);
    await draw(canvas,4.935);
    await draw(canvas,4.935,4.94);
    const webm=type.startsWith('video/webm');
    assert.deepEqual(log.random,[webm?4.935+1/96:4.935,webm?4.935+1/96:4.935,4.935,webm?4.94-.0002:4.935]);
    controller.abort();
  }
  for(const prior of [4.608,4.99]){
    const {compare,controller,log}=setup({prior});
    await assert.rejects(compare()({dataset:{}},4.935,9),/timestamp/);
    assert.equal(log.frames.length,0);
    controller.abort();
  }
});

test('comparison never paints an old, out-of-bounds or cancelled sample',async()=>{
  for(const opts of [{random:'block'},{random:'fail'},{random:'good',start:.7},{prior:5}]){
    let release;
    const block=new Promise(resolve=>release=resolve);
    const {compare,controller,log}=setup({...opts,block});
    const draw=compare();
    const canvas={width:360,height:203,dataset:{},getContext:()=>({})};
    await assert.rejects(draw(canvas,-1));
    await assert.rejects(draw(canvas,10.1));
    const check=assert.rejects(draw(canvas,6));
    if(opts.random==='block'){
      await new Promise(resolve=>setImmediate(resolve));
      controller.abort();release();
    }
    await check;
    controller.abort();
    assert.equal(log.opens,log.closes);
    assert.equal(log.frames.length,0);
    assert.equal(canvas.dataset.pts,undefined);
  }
});

test('WebM keeps the actual presentation stamp through a verified display hold',async()=>{
  for(const type of ['video/webm;codecs=vp8','video/mp4']){
    const {read,controller,log}=setup({type,offset:-.12,durationAtTarget:.24});
    const image=await read(.125);
    if(type==='video/mp4')assert.equal(image,'legacy');
    else {
      assert.equal(read.stamp(image).pts,.125+1/96-.12);
      assert.equal(read.stamp(image).duration,.24);
      assert.equal(read.stamp({}),undefined);
      assert.equal(log.seeks.length,0);
      image.close();
    }
    controller.abort();
    assert.equal(log.freed,1);
  }
  const {read,controller}=setup({offset:-.12,durationAtTarget:.09});
  assert.equal(await read(.125),'legacy');
  controller.abort();
});

const bt709={matrix:'bt709',transfer:'bt709',primaries:'bt709',fullRange:false};
// Non-packed planes make it observable if the reader guesses strides instead
// of passing through the layout returned by VideoFrame.copyTo.
const planes=[{offset:0,stride:736},{offset:736*406,stride:368},{offset:736*406+368*203,stride:368}];
function colorReader(opts={}){
  const {width=720,height=406,rotation=0,fail}=opts;
  const events={opened:0,copied:0,closed:0,created:[],drawn:[],released:0};
  const bytes=raw=>new Uint8Array(raw.buffer??raw,raw.byteOffset??0,raw.byteLength);
  const media={
    videoWidth:width,videoHeight:height,
    track:{async getDecoderConfig(){
      if(fail==='config')throw Error('no config');
      return {codec:opts.codec??'vp8',colorSpace:opts.tags};
    }},
    sample:{rotation,displayWidth:width,displayHeight:height,toVideoFrame(){
      if(fail==='frame')throw Error('no frame');
      events.opened++;
      return {
        timestamp:Math.round(this.timestamp*1e6),format:'I420',rotation,
        displayWidth:width,displayHeight:height,codedWidth:width,codedHeight:height,
        visibleRect:{x:0,y:0,width,height},
        colorSpace:{...bt709,matrix:'smpte170m'},...opts.frame,
        allocationSize:()=>736*406*1.5,
        async copyTo(raw){
          events.copied++;
          if(opts.block)await opts.block;
          if(fail==='copy')throw Error('copy failed');
          planes.forEach(({offset},i)=>{bytes(raw)[offset]=80+i;});
          return planes;
        },
        close(){events.closed++;}
      };
    }},
    VideoFrame:class {
      constructor(raw,init){
        if(fail==='construct')throw Error('frame rejected');
        this.timestamp=init.timestamp;
        events.created.push({init:structuredClone(init),values:planes.map(p=>bytes(raw)[p.offset])});
      }
      close(){events.released++;this.closed=true;}
    },
    drawImage(frame,...args){
      if(fail==='draw')throw Error('draw failed');
      this.level=frame.timestamp>=1e7?180:60;
      events.drawn.push([frame instanceof media.VideoFrame && !frame.closed,...args]);
    }
  };
  return {...setup({media,type:opts.type,random:opts.random??true,durationAtTarget:.067,timeout:opts.timeout}),events};
}

test('untagged VP8 uses the same I420 planes and BT.709 for grid pictures and exact retries',async()=>{
  const {read,log,events,controller}=colorReader({type:'video/webm;codecs=vp8',
    tags:{matrix:null,transfer:null,primaries:null,fullRange:null}});
  const times=[.125,.125+1/24];
  for(const t of times){
    const image=await read(t);
    assert.equal(read.stamp(image).pts,t+1/96-.01);
    image.close();
  }
  controller.abort();
  assert.deepEqual(events.drawn,times.map(()=>[true,0,0,360,203]));
  assert.equal(events.created.length,2);
  for(const [i,{init,values}] of events.created.entries()){
    assert.equal(init.format,'I420');
    assert.equal(init.timestamp,Math.round((times[i]+1/96-.01)*1e6));
    assert.deepEqual([init.codedWidth,init.codedHeight],[720,406]);
    assert.deepEqual(init.layout,planes);
    assert.deepEqual(init.colorSpace,bt709);
    assert.deepEqual(values,[80,81,82]);
  }
  assert.deepEqual([events.closed,events.released,log.freed],[2,2,2]);
  assert.deepEqual(log.frames,[]);
  assert.deepEqual(log.seeks,[]);
});

test('terminal and comparison pictures use the same colour conversion without changing their timestamps',async()=>{
  const {read,log,events,controller,canvas,compare}=colorReader({random:false,frame:{colorSpace:{...bt709,fullRange:true}}});
  const prior=await read(9.875);
  const last=read.terminal(9.875);
  assert.equal(read.stamp(prior).pts,9.87);
  assert.equal(read.stamp(last.image).pts,10);
  prior.close();
  last.image.close();
  canvas.dataset={};
  await compare()(canvas,9.875,10);
  assert.equal(canvas.dataset.pts,'9870');
  controller.abort();
  assert.deepEqual(events.created.map(f=>f.init.timestamp),[9870000,10000000,9870000]);
  assert.deepEqual(events.created.map(f=>f.init.colorSpace),[bt709,bt709,bt709]);
  assert.deepEqual([events.drawn.length,events.closed,events.released,log.freed],[3,3,3,3]);
  assert.equal(log.opens,log.closes);
});

test('explicit track tags, other formats, native BT.709 and incompatible geometry use the original draw',async()=>{
  for(const opts of [
    {type:'video/mp4'},{codec:'vp09.00.10.08'},
    {tags:{primaries:'bt709'}},{tags:{matrix:'smpte170m'}},{tags:{transfer:'bt709'}},{tags:{fullRange:false}},
    {frame:{format:'NV12'}},{frame:{colorSpace:bt709}},{rotation:180},{frame:{rotation:90}},{frame:{flip:true}},
    {frame:{visibleRect:{x:0,y:0,width:718,height:406}}},{frame:{displayHeight:404}},
    {frame:{visibleRect:{x:0,y:0,width:718,height:406},displayWidth:718}},
    {frame:{visibleRect:{x:0,y:0,width:720,height:404},displayHeight:404}},
    {width:1282},{height:1282}
  ]){
    const {read,log,events,controller}=colorReader(opts);
    const image=await read(.125);
    controller.abort();
    assert.equal(log.frames.length,1,JSON.stringify(opts));
    assert.deepEqual([events.copied,events.drawn.length,events.created.length],[0,0,0],JSON.stringify(opts));
    assert.equal(events.closed,events.opened);
    assert.equal(log.freed,1);
    assert.deepEqual(log.seeks,[]);
    image.close();
  }
});

test('color conversion errors release all frames and paint the same sample without seeking',async()=>{
  for(const fail of ['config','frame','copy','construct','draw']){
    const {read,log,events,controller}=colorReader({fail});
    const image=await read(.125);
    controller.abort();
    assert.deepEqual(log.frames,[[.125+1/96,0,0,360,203]],fail);
    assert.equal(events.copied,['copy','construct','draw'].includes(fail)?1:0,fail);
    assert.equal(events.closed,events.opened,fail);
    assert.equal(events.released,fail==='draw'?1:0,fail);
    assert.equal(log.freed,1);
    assert.deepEqual(log.seeks,[]);
    assert.equal(read.stamp(image).duration,.067);
    image.close();
  }
});

test('an aborted or timed-out plane copy cannot paint over a later picture',async()=>{
  for(const abort of [true,false]){
    let release;
    const block=new Promise(resolve=>{release=resolve;});
    const {read,log,events,controller}=colorReader({block,timeout:abort?500:20});
    const pending=read(.125);
    await new Promise(resolve=>setImmediate(resolve));
    if(abort)controller.abort();
    assert.equal(events.copied,1);
    assert.equal(await pending,abort?null:'legacy');
    release();
    await new Promise(resolve=>setImmediate(resolve));
    assert.deepEqual([events.closed,log.freed,log.closes],[1,1,1]);
    assert.equal(events.released,events.created.length);
    assert.deepEqual(events.drawn,[]);
    assert.deepEqual(log.frames,[]);
    assert.deepEqual(log.seeks,abort?[]:[.125]);
    controller.abort();
  }
});

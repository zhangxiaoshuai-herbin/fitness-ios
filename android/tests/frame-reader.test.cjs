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
  const log={modes:[],checks:[],opens:0,closes:0,freed:0,seeks:[],frames:[],targets:[],returns:0};
  const controller=new AbortController();
  const window={trainingSequence:()=>async t=>{log.seeks.push(t);return 'legacy';}};
  const asset=new Blob(['sample'],{type:opts.type??'video/webm'});
  const api={
    BlobSource:class {constructor(blob){assert.equal(blob,asset);}},
    Input:class {
      constructor(){log.opens++;}
      getPrimaryVideoTrack(){
        return {canDecode:async()=>opts.support!==false,getDisplayWidth:()=>opts.width??720,
          getDecoderConfig:async()=>{if(opts.badConfig)throw Error('config');return opts.config;},
          getDisplayHeight:()=>406,getFirstTimestamp:()=>opts.start??0};
      }
      dispose(){log.closes++;}
    },
    VideoSampleSink:class {
      constructor(track,options){
        log.modes.push(options?.hardwareAcceleration);
        if(opts.random)this.getSample=async target=>{
          log.random??=[];
          log.random.push(target);
          (log.randomModes??=[]).push(options?.hardwareAcceleration);
          if(opts.random==='fail')throw Error('unsupported seek');
          if(opts.random==='block')await opts.block;
          return {timestamp:target-(opts.random==='stale' ? .2 : .01),
              draw(ctx,x,y,w,h){log.frames.push([target,x,y,w,h]);},
              close(){log.freed++;}};
        };
      }
      async getSample(target){
        if(opts.hang)await opts.hang;
        const terminal=target>=10;
        return {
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
            return {value:{timestamp:target+(opts.offset??-.01),duration:opts.durationAtTarget,
              draw(ctx,x,y,w,h){log.frames.push([target,x,y,w,h]);},
              close(){log.freed++;}
            }};
          },
          async return(){log.returns++;}
        };
      }
    }
  };
  vm.runInNewContext(script,{api,window,Blob,VideoDecoder:opts.missing?undefined:class {
      static async isConfigSupported(config){
        if(opts.badCheck)throw Error('unsupported');
        log.checks.push(config);
        return {supported:opts.supported!==false};
      }
    },
    createImageBitmap:async()=>({n:log.frames.length,close(){log.bitmapClosed=true;}}),
    clearTimeout,setTimeout:(fn,ms)=>setTimeout(fn,opts.timeout??ms)});
  const video={duration:opts.duration??10,muted:true,videoWidth:720,videoHeight:406};
  const ctx={level:opts.seen??60,getImageData(){return {data:new Uint8Array(512).fill(this.level)};}};
  const canvas={width:360,height:203,getContext:()=>ctx};
  const read=window.trainingSequence(video,canvas,10,controller.signal,asset,opts.from??0);
  return {read,log,controller,compare:()=>window.trainingCompareReader(video,asset,controller.signal)};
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
  await new Promise(resolve=>setImmediate(resolve));
  assert.equal(log.random.length,1);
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

const vp8={codec:'vp8',codedWidth:720,codedHeight:406,colorSpace:{matrix:undefined,fullRange:null}};

test('only off-grid VP8 checks use the alternate decoder, including after discarding a prefetch',async()=>{
  const {read,compare,controller,log}=setup({config:vp8,random:'good',type:'video/webm;codecs=vp8'});
  const grid=await read(.125);
  assert.equal(read.stamp(grid).pts,.125+1/96-.01);
  grid.close();
  assert.equal(log.checks.length,0);
  (await read(.25)).close();
  (await read(.125+1/24)).close();
  (await read(.125+2/24)).close();
  (await read(.25)).close();
  assert.deepEqual(log.randomModes,['prefer-software','prefer-software',undefined]);
  const tail=setup({config:vp8});
  const before=await tail.read(9.875),last=tail.read.terminal(9.875);
  assert.equal(last.time,10);
  before.close();last.image.close();
  const canvas={width:360,height:203,dataset:{},getContext:()=>({})};
  await compare()(canvas,4.485,10);
  assert.equal(canvas.dataset.pts,'4485');
  tail.controller.abort();
  assert.deepEqual(tail.log.modes,[undefined]);
  assert.deepEqual(log.modes,[undefined,'prefer-software',undefined]);
  assert.equal(log.checks.length,1);
  assert.ok(log.checks.every(c=>c.hardwareAcceleration==='prefer-software' && c.codec==='vp8'));
  assert.equal(vp8.hardwareAcceleration,undefined);
  controller.abort();
  assert.equal(log.opens,log.closes);
});

test('other videos and unsupported software decoding keep the platform decoder',async()=>{
  for(const opts of [
    {type:'video/mp4'},{supported:false},{badCheck:true},{badConfig:true},
    {config:{...vp8,codec:'vp09.00.10.08'}},{config:{...vp8,codedWidth:1920}},
    {config:{...vp8,codedHeight:1920}},{config:{...vp8,codedHeight:0}},
    ...[{matrix:'bt709'},{primaries:'bt709'},{fullRange:false},{transfer:'bt709'}]
       .map(colorSpace=>({config:{...vp8,colorSpace}}))
  ]){
    const {read,controller,log}=setup({config:vp8,random:true,...opts});
    (await read(.125)).close();
    const image=await read(.125+1/24);
    assert.deepEqual(log.modes,[undefined],JSON.stringify(opts));
    assert.deepEqual(log.seeks,[]);
    assert.equal(log.frames.length,2);
    assert.deepEqual(log.randomModes,[undefined]);
    image.close();
    controller.abort();
  }
});

test('abort while selecting the second decoder prevents any new sample',async()=>{
  const {read,controller,log}=setup({config:vp8,random:true});
  (await read(.125)).close();
  const retry=read(.125+1/24);
  controller.abort();
  assert.equal(await retry,null);
  await new Promise(resolve=>setImmediate(resolve));
  assert.equal(log.random,undefined);
  assert.equal(log.freed,1);
  assert.equal(log.closes,1);
  assert.equal(log.frames.length,1);
});

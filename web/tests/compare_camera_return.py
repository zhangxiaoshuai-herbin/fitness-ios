"""Compare the last squat on identical camera frames against Android v120.

Run from a checkout with the git history and the same local assets used by
voice_motion.py. No clips or pictures are exported. The three start offsets
share a recording. Only the explicit fast recheck can take an earlier frame.
A missed rep is reported, not treated as permission to relax identity checks.
"""
import os
import subprocess
from functools import partial
from http.server import ThreadingHTTPServer
from threading import Thread
from playwright.sync_api import sync_playwright
from photo_to_report import Files, ROOT, model_files, start_locked

BASE = '5970a07558fe646329b27276d63f1fdeb5f3b22b'
CHECK = """async () => {
  const camera=document.getElementById('live'), frames=[];
  const snap=(_,info)=>{
    const ms=Math.round(fixture.currentTime*1000);
    if((ms<50 || ms>=7140) && (!frames.length || info.mediaTime>frames.at(-1).clock)){
      const canvas=document.createElement('canvas');
      canvas.width=720;canvas.height=406;
      canvas.getContext('2d',{alpha:false}).drawImage(camera,0,0,720,406);
      frames.push({ms,canvas,clock:info.mediaTime});
    }
    if(!fixture.ended)camera.requestVideoFrameCallback(snap);
  };
  camera.requestVideoFrameCallback(snap);
  await new Promise(ok=>setTimeout(ok,180));
  const ended=new Promise((ok,no)=>{
    const timer=setTimeout(()=>no(new Error('camera timeout')),18000);
    fixture.onended=()=>{clearTimeout(timer);ok();};
  });
  await fixture.play();await ended;
  const start=frames.findIndex(f=>f.ms>7250);
  if(start<1 || frames[0].ms>=50 || frames.at(-1).ms<9600)throw new Error('incomplete capture');
  const results=[];
  for(const version of ['v120','current']){
    const worker=new Worker(version==='v120'?'./baseline/photo-worker.js':'./photo-worker.js');
    async function infer(msg,frame){
      if(frame)msg.image=await createImageBitmap(frame.canvas);
      return new Promise((resolve,reject)=>{
        const timer=setTimeout(()=>reject(new Error('no inference')),25000);
        worker.onmessage=({data})=>{
          clearTimeout(timer);
          if(data.failed)reject(new Error('inference failed'));else resolve(data);
        };
        worker.onerror=reject;
        worker.postMessage(msg,msg.image?[msg.image]:[]);
      });
    }
    try{
      await infer({});
      const shot=await infer({},frames[0]);
      if(shot.options.length!==1 || !shot.options[0].cue)throw new Error('invalid opening');
      for(let phase=0;phase<3;phase++){
        let refresh=false, last=null;
        const row={version,phase,returns:[],discarded:[],gaps:[],lost:[]};
        for(let i=start+phase;i<frames.length;){
          const {ms,clock}=frames[i];
          const r=await infer({check:shot.options[0].cue,allowRetry:!refresh,
            canRefresh:!refresh,refresh,clock,coach:{token:phase+1,kind:'squat'}},frames[i]);
          if(refresh && last!=null)row.gaps.push(Math.round((clock-last)*1000));
          if(r.refresh){
            if(refresh || r.match || r.coach || r.count!==2)throw new Error('unsafe retry');
            row.discarded.push(ms);
          }else if(!r.match || r.count!==1)row.lost.push(ms);
          else{
            if(refresh){
              if(last==null || clock-last>.21)throw new Error('stale recovery');
            }
            last=clock;
          }
          if(r.coach){
            if(!r.match || !r.coach.complete || r.coach.issue || ms<8700 || row.returns.length)
              throw new Error('unexpected cue');
            row.returns.push(ms);
          }
          refresh=!!r.refresh;
          i+=refresh?2:3;
        }
        results.push(row);
      }
    }finally{worker.terminate();}
  }
  return results;
}"""


def compare(browser, origin):
    scripts={}
    for name in ['photo-worker','rep-cycles','pose-model','review-tracking','training-appearance']:
        scripts[name+'.js']=subprocess.check_output(
            ['git','show',f'{BASE}:web/dist/{name}.js'],cwd=ROOT)
    page,errors=start_locked(browser,origin)
    try:
        page.locator('#photo-secondary').click()
        page.route('**/baseline/*.js',lambda route:route.fulfill(
            content_type='application/javascript',body=scripts[route.request.url.split('/')[-1]]))
        rows=page.evaluate(CHECK)
        assert not errors,errors
        for row in rows:
            print(row,flush=True)
        for version in ['v120','current']:
            phases=[r for r in rows if r['version']==version]
            assert len(phases)==3
            print(version,'confirmed',sum(len(r['returns']) for r in phases),'of 3 offsets',flush=True)
    finally:
        page.close()


if __name__=='__main__':
    Files.models=model_files()
    with ThreadingHTTPServer(('127.0.0.1',0),partial(Files,directory=str(ROOT/'dist'))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as pw:
                browser=pw.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'),
                    args=['--autoplay-policy=no-user-gesture-required','--enable-unsafe-swiftshader'])
                compare(browser,f'http://127.0.0.1:{server.server_port}/')
                browser.close()
        finally:
            server.shutdown()
